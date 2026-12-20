// Explicit opt-in integration test. Only communicates with a fresh thread in an empty folder.
import Foundation

@main @MainActor
struct TalkLive {
    struct Failure: Error { let stage: String }
    static func check(_ condition: Bool, _ stage: String) throws {
        if !condition { throw Failure(stage: stage) }
        print("PASS", stage)
        fflush(stdout)
    }

    static func wait(_ chat: Conversation) async throws {
        for _ in 0..<900 {
            if chat.active == nil && !chat.loading && !chat.sending { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw Failure(stage: "timeout")
    }

    static func main() async {
        guard CommandLine.arguments.dropFirst().first == "--live" else { print("Pass --live to use Codex"); exit(2) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AgentHQ-Echo-" + UUID().uuidString)
        let first = CodexClient(directory: folder), second = CodexClient(directory: folder)
        var created: Conversation?
        var connected = first
        var passed = false
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let store = TalkStore(client: first)
            let initial = try await first.request("thread/loaded/list")
            try check((initial["data"] as? [String])?.isEmpty == true, "isolated local app-server")
            await store.newChat(directory: folder, readOnly: true)
            guard let chat = store.selected else { throw Failure(stage: store.problem ?? "start") }
            created = chat
            let marker = "HQ" + String(UUID().uuidString.prefix(7))
            chat.draft = "This is an isolated chat connection test. Do not use any tools, files or other agents. Reply with exactly \(marker)."
            await store.send(chat)
            try check(chat.notice == nil && chat.draft.isEmpty, chat.notice ?? "real Codex accepted the message")
            try await wait(chat)
            try check(chat.lastReply.contains(marker), chat.notice ?? "reply echoed random marker")
            try check(!chat.streaming.isEmpty, "received live text deltas")
            try check(store.unread.contains(chat.id), "background unread status")
            first.close()
            try await Task.sleep(nanoseconds: 900_000_000)
            let reopened = TalkStore(client: second)
            connected = second
            reopened.open(id: chat.id, name: "Test", title: "Test")
            guard let other = reopened.selected else { throw Failure(stage: "reopen") }
            try await Task.sleep(nanoseconds: 100_000_000)
            try await wait(other)
            try check(other.ready && other.lines.contains(where: { !$0.user && $0.text.contains(marker) }),
                      other.notice ?? "restored transcript over a new connection")
            other.draft = "No tools. Repeat the code from your previous reply."
            await reopened.send(other)
            try check(other.draft.isEmpty, other.notice ?? "resumed the same Codex thread")
            if other.active != nil {
                other.draft = "Also end your reply with the word GREEN. No tools."
                await reopened.send(other)
                try check(other.draft.isEmpty, other.notice ?? "active turn accepted steering input")
            }
            try await wait(other)
            try check(other.lastReply.contains(marker), other.notice ?? "retained the original context")
            print("Steering reflected in final text:", other.lastReply.contains("GREEN"))
            passed = true
        } catch { print("FAIL", error) }
        if let created {
            do {
                _ = try await connected.request("thread/archive", ["threadId": created.id])
                print("Archived only the new echo thread.")
            } catch { print("Test conversation could not be archived.") }
        }
        first.close()
        second.close()
        try? FileManager.default.removeItem(at: folder)
        if !passed { exit(1) }
    }
}
