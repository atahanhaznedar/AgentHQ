import Foundation

typealias Packet = [String: Any]

enum TalkError: Error, LocalizedError {
    case missing, disconnected, timeout, invalid, busy, owned, duplicate, unavailable, server(Int, String)
    var errorDescription: String? {
        switch self {
        case .missing: return "Install the Codex CLI and sign in to use chat."
        case .disconnected: return "Connection lost. Refresh the conversation before sending again."
        case .timeout: return "No confirmation from Codex. Refresh to check delivery."
        case .invalid: return "Unexpected reply. Check your Codex CLI version."
        case .busy: return "Another Codex client is working here. Queue a message for its next turn."
        case .owned: return "Codex still has this chat open. Retry after it releases the chat, or continue with a read-only copy of its history."
        case .duplicate: return "Already sending a message."
        case .unavailable: return "This session is unavailable. Refresh or choose another conversation."
        case .server(_, let message): return message
        }
    }
}

/// A private stdio connection. No listening socket, shell, saved token or command-line prompt.
@MainActor
final class CodexClient {
    var event: ((String, Packet) -> Void)?
    var disconnected: (() -> Void)?
    var approval: ((String, Packet, @escaping (Bool) -> Void) -> Void)?
    var question: ((Packet, String, @escaping (Packet) throws -> Void) -> Bool)?
    private var child: Process?
    private var input: FileHandle?
    private var sequence = 0
    private var generation = 0
    private var startup: Task<Void, Error>?
    private var pending: [Int: CheckedContinuation<Packet, Error>] = [:]
    private let writer = DispatchQueue(label: "local.agenthq.talk.stdin")
    private let executable: URL?
    private let workingDirectory: URL

    init(executable: URL? = nil, directory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.executable = executable ?? Self.findCLI()
        self.workingDirectory = directory
    }

    private static func findCLI() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [
            "/Applications/Codex.app/Contents/Resources/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            home + "/Applications/Codex.app/Contents/Resources/codex",
            home + "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", home + "/.local/bin/codex"
        ]
        return paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }

    func request(_ method: String, _ params: Packet = [:]) async throws -> Packet {
        if let startup { try await startup.value }
        else if child == nil {
            let task = Task { try await self.connect() }
            startup = task
            defer { startup = nil }
            do { try await task.value }
            catch { close(); throw error }
        }
        try Task.checkCancellation()
        return try await rpc(method, params)
    }

    private func connect() async throws {
        guard let executable else { throw TalkError.missing }
        let process = Process(), inPipe = Pipe(), outPipe = Pipe()
        process.executableURL = executable
        process.currentDirectoryURL = workingDirectory
        process.arguments = ["app-server", "--stdio"]
        var environment = ProcessInfo.processInfo.environment
        for key in ["CODEX_THREAD_ID","CODEX_SESSION_ID","CODEX_TOOL_CALL_ID","CODEX_INTERNAL_ORIGINATOR_OVERRIDE"] {
            environment.removeValue(forKey: key)
        }
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw TalkError.missing }
        generation += 1
        let epoch = generation
        child = process
        input = inPipe.fileHandleForWriting
        let reader = outPipe.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let more = reader.availableData
                if more.isEmpty { break }
                buffer.append(more)
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer[..<end]
                    if let object = try? JSONSerialization.jsonObject(with: line) as? Packet {
                        DispatchQueue.main.async { [weak self] in
                            if self?.generation == epoch { self?.receive(object) }
                        }
                    }
                    buffer.removeSubrange(...end)
                }
                if buffer.count > 32 * 1024 * 1024 { break }
            }
            DispatchQueue.main.async { [weak self] in self?.lost(epoch) }
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        // The local thread queue is still an experimental app-server method.
        _ = try await rpc("initialize", ["clientInfo": ["name": "agenthq", "title": "AgentHQ", "version": version],
                                        "capabilities": ["experimentalApi": true]])
        try send(["method": "initialized"])
    }

    func close() {
        generation += 1
        let old = child, pipe = input
        child = nil
        input = nil
        writer.async { try? pipe?.close() }
        if let old {
            DispatchQueue.global().asyncAfter(deadline: .now()+3) {
                if old.isRunning { old.terminate() }
            }
        }
        let requests = pending
        pending.removeAll()
        for request in requests.values { request.resume(throwing: TalkError.disconnected) }
    }

    private func lost(_ epoch: Int) {
        guard generation == epoch else { return }
        close()
        disconnected?()
    }

    private func send(_ payload: Packet) throws {
        guard let input, child?.isRunning == true else { throw TalkError.disconnected }
        let data = try JSONSerialization.data(withJSONObject: payload) + Data([10])
        let epoch = generation
        writer.async { [weak self] in
            do { try input.write(contentsOf: data) }
            catch { DispatchQueue.main.async { [weak self] in self?.lost(epoch) } }
        }
    }

    private func rpc(_ method: String, _ params: Packet) async throws -> Packet {
        sequence += 1
        let id = sequence
        return try await withCheckedThrowingContinuation { continuation in
            do {
                try send(["id": id, "method": method, "params": params])
                pending[id] = continuation
                DispatchQueue.main.asyncAfter(deadline: .now()+30) { [weak self] in
                    self?.pending.removeValue(forKey: id)?.resume(throwing: TalkError.timeout)
                }
            } catch { continuation.resume(throwing: error) }
        }
    }

    private func receive(_ object: Packet) {
        if let method = object["method"] as? String {
            let params = object["params"] as? Packet ?? [:]
            guard let id = object["id"] else { event?(method, params); return }
            let epoch = generation
            if method == "item/tool/requestUserInput" {
                let respond: (Packet) throws -> Void = { [weak self] result in
                    guard let self, self.generation == epoch else { throw TalkError.disconnected }
                    try self.send(["id": id, "result": result])
                }
                if question?(params, Self.requestKey(id), respond) != true {
                    try? send(["id": id, "error": ["code": -32602, "message": "Question unavailable"]])
                }
            } else if ["item/commandExecution/requestApproval", "item/fileChange/requestApproval"].contains(method) {
                let reply: (Bool) -> Void = { [weak self] accepted in
                    guard let self, self.generation == epoch else { return }
                    try? self.send(["id": id, "result": ["decision": accepted ? "accept" : "decline"]])
                }
                if let approval { approval(method, params, reply) } else { reply(false) }
            } else {
                try? send(["id": id, "error": ["code": -32601, "message": "Unsupported request in AgentHQ"]])
                event?("unsupported", params)
            }
        } else if let id = object["id"] as? Int, let continuation = pending.removeValue(forKey: id) {
            if let error = object["error"] as? Packet {
                let text = (error["message"] as? String ?? "").lowercased()
                if text.contains("already has an active writer") {
                    continuation.resume(throwing: TalkError.owned)
                    return
                }
                let message: String
                if text.contains("auth") || text.contains("login") { message = "Sign in to Codex and refresh." }
                else if text.contains("active turn") { message = "This turn changed. Refresh to check delivery." }
                else if text.contains("not found") { message = "Codex could not find this conversation." }
                else { message = "Codex declined the request. Refresh or open the conversation in Codex." }
                continuation.resume(throwing: TalkError.server(error["code"] as? Int ?? 0, message))
            } else if let result = object["result"] as? Packet {
                continuation.resume(returning: result)
            } else { continuation.resume(throwing: TalkError.invalid) }
        }
    }

    static func requestKey(_ value: Any) -> String {
        value is String ? "s:" + String(describing: value) : "n:" + String(describing: value)
    }
}
