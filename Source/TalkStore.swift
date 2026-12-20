import Foundation
import Combine

struct TalkLine: Identifiable {
    let id: String
    let user: Bool
    var text: String
}

@MainActor
final class Conversation: ObservableObject, Identifiable {
    nonisolated let id: String
    let name: String
    let title: String
    let leadID: String?
    @Published var lines = [TalkLine]()
    @Published var draft = ""
    @Published var notice: String?
    @Published var active: String?
    @Published var external = false
    @Published var loading = false
    @Published var sending = false
    @Published var ready = false
    @Published var lastReply = ""
    var loaded = false
    var finished = Set<String>()
    var streaming = Set<String>()
    var cursor: String?
    @Published var older = false
    var canSend: Bool { ready && !loading && !sending && !external && leadID == nil }
    init(id: String, name: String, title: String, leadID: String? = nil) {
        self.id = id
        self.name = name
        self.title = title
        self.leadID = leadID
    }

    static func transcript(_ turns: [Packet]) -> [TalkLine] {
        turns.reversed().flatMap { turn in
            (turn["items"] as? [Packet] ?? []).compactMap { item -> TalkLine? in
                guard let id = item["id"] as? String else { return nil }
                let text: String, user: Bool
                switch item["type"] as? String {
                case "userMessage":
                    user = true
                    text = (item["content"] as? [Packet] ?? []).compactMap {
                        $0["type"] as? String == "text" ? $0["text"] as? String : nil
                    }.joined(separator: "\n")
                case "agentMessage":
                    user = false
                    text = item["text"] as? String ?? ""
                default: return nil
                }
                return text.isEmpty ? nil : TalkLine(id: id, user: user, text: text)
            }
        }
    }

    func put(_ line: TalkLine) {
        if let n = lines.firstIndex(where: { $0.id == line.id }) { lines[n] = line }
        else { lines.append(line) }
    }
}

/// Each send targets one concrete thread and, when steering, one concrete turn.
/// Only ever register a live turn after this connection successfully starts it.
@MainActor
final class TalkStore: ObservableObject {
    let client: CodexClient
    @Published private(set) var sessions = [Conversation]()
    @Published var selected: Conversation?
    @Published var unread = Set<String>()
    @Published var waiting = Set<String>()
    @Published var starting = false
    @Published var problem: String?
    var onState: ((String, String, String) -> Void)?
    var isBusyElsewhere: ((String) -> Bool)?
    var onReply: ((Conversation, String) -> Void)?
    var approve: ((Conversation, String, @escaping (Bool) -> Void) -> Void)?
    var visible = false
    private let defaults: UserDefaults?
    private var known: [String: Conversation] = [:]
    private var activeOwners = Set<String>()

    init(client: CodexClient, defaults: UserDefaults? = nil) {
        self.client = client
        self.defaults = defaults
        client.event = { [weak self] in self?.handle($0, $1) }
        client.disconnected = { [weak self] in
            guard let self else { return }
            for chat in self.sessions {
                chat.loaded = false
                chat.ready = false
                chat.active = nil
                chat.notice = TalkError.disconnected.localizedDescription
                self.state(chat, "offline")
            }
            self.waiting.removeAll()
            self.activeOwners.removeAll()
        }
        client.approval = { [weak self] method, params, reply in
            guard let self, let key = params["threadId"] as? String, let chat = self.known[key],
                  let id = params["turnId"] as? String, chat.active == id, let approve = self.approve,
                  !self.waiting.contains(key) else { reply(false); return }
            let command = params["command"] as? String
            let detail = method.contains("fileChange") ? params["grantRoot"] as? String : command
            guard let detail, !detail.isEmpty else {
                chat.notice = "Declined a request without enough detail. Review it in Codex."
                reply(false)
                return
            }
            self.waiting.insert(key)
            self.state(chat, "approval")
            approve(chat, detail) { [weak self] allowed in
                self?.waiting.remove(key)
                reply(allowed && chat.active == id)
                self?.state(chat, chat.active == nil ? "idle" : "thinking")
            }
        }
        for id in (defaults?.stringArray(forKey: "TalkThreads") ?? []).prefix(12) where UUID(uuidString: id) != nil {
            _ = register(id, "Codex " + id.suffix(4).uppercased(), "Recent conversation")
        }
    }

    @discardableResult
    private func register(_ id: String, _ name: String, _ title: String, _ lead: String? = nil) -> Conversation {
        if let chat = known[id] { return chat }
        let chat = Conversation(id: id, name: name, title: title, leadID: lead)
        sessions.append(chat)
        known[id] = chat
        return chat
    }

    func select(_ chat: Conversation) {
        if let old = selected, old !== chat, old.active == nil { state(old, "idle") }
        selected = chat
        unread.remove(chat.id)
        problem = nil
        state(chat, chat.active == nil ? "chat" : "thinking")
        if (!chat.ready || !chat.loaded) && !chat.loading && chat.active == nil {
            Task { await self.refresh(chat) }
        }
    }

    func open(id: String, name: String, title: String, lead: String? = nil) {
        guard UUID(uuidString: id) != nil else { problem = "This is not a Codex session."; return }
        select(register(id, name, title, lead))
    }

    func route(_ agent: Conversation) {
        guard let id = agent.leadID, UUID(uuidString: id) != nil else { return }
        let chat = register(id, "Codex " + id.suffix(4).uppercased(), agent.title)
        if chat.draft.isEmpty {
            chat.draft = "For \(agent.name): " + agent.draft
        }
        select(chat)
    }

    private func remember(_ chat: Conversation) {
        guard chat.leadID == nil, let defaults else { return }
        let old = defaults.stringArray(forKey: "TalkThreads") ?? []
        defaults.set([chat.id] + old.filter { $0 != chat.id }.prefix(11), forKey: "TalkThreads")
    }

    func newChat(directory: URL, readOnly: Bool = false) async {
        guard !starting else { return }
        starting = true
        defer { starting = false }
        do {
            // The desktop activity index omits an unclassified app-server session.
            var params: Packet = ["cwd": directory.path, "ephemeral": false, "threadSource": "user"]
            if readOnly { params["sandbox"] = "read-only" }
            let reply = try await client.request("thread/start", params)
            guard let thread = reply["thread"] as? Packet, let id = thread["id"] as? String,
                  UUID(uuidString: id) != nil else { throw TalkError.invalid }
            let chat = register(id, "Codex " + id.suffix(4).uppercased(), directory.lastPathComponent)
            chat.loaded = true
            chat.ready = true
            select(chat)
        } catch { problem = error.localizedDescription }
    }

    private func history(_ chat: Conversation, cursor: String? = nil) async throws -> (lines: [TalkLine], busy: Bool, cursor: String?) {
        var parameters: Packet = ["threadId": chat.id, "itemsView": "full", "sortDirection": "desc", "limit": 10]
        if let cursor { parameters["cursor"] = cursor }
        let page = try await client.request("thread/turns/list", parameters)
        guard let turns = page["data"] as? [Packet] else { throw TalkError.invalid }
        let busy = turns.first?["status"] as? String == "inProgress"
        return (Conversation.transcript(turns), busy, page["nextCursor"] as? String)
    }

    func refresh(_ chat: Conversation, older: Bool = false) async {
        guard !chat.loading, !chat.sending, chat.active == nil else { return }
        chat.loading = true
        defer { chat.loading = false }
        do {
            let page = try await history(chat, cursor: older ? chat.cursor : nil)
            if older {
                let ids = Set(chat.lines.map(\.id))
                chat.lines = page.lines.filter { !ids.contains($0.id) } + chat.lines
            } else {
                chat.lines = page.lines
                chat.external = page.busy || isBusyElsewhere?(chat.id) == true
                chat.ready = true
            }
            chat.cursor = page.cursor
            chat.older = page.cursor != nil
            chat.notice = nil
        } catch {
            if !older { chat.ready = false }
            chat.notice = error.localizedDescription
        }
    }

    func send(_ chat: Conversation) async {
        let message = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard chat.canSend, !message.isEmpty, message.utf8.count <= 32000 else { return }
        chat.sending = true
        chat.notice = nil
        defer { chat.sending = false }
        let target = chat.active
        let input: [Packet] = [["type": "text", "text": message]]
        let nonce = UUID().uuidString.lowercased()
        do {
            if let target {
                let reply = try await client.request("turn/steer", ["threadId": chat.id, "expectedTurnId": target,
                              "input": input, "clientUserMessageId": nonce])
                guard reply["turnId"] as? String == target else { throw TalkError.invalid }
            } else {
                if !chat.loaded || !chat.lines.isEmpty {
                    let page = try await history(chat)
                    guard !page.busy, isBusyElsewhere?(chat.id) != true else {
                        chat.external = true
                        throw TalkError.busy
                    }
                    if !chat.loaded {
                        let reply = try await client.request("thread/resume", ["threadId": chat.id, "excludeTurns": true])
                        guard let thread = reply["thread"] as? Packet, thread["id"] as? String == chat.id,
                              (thread["status"] as? Packet)?["type"] as? String != "active"
                        else { throw TalkError.busy }
                        chat.loaded = true
                    }
                }
                chat.lastReply = ""
                activeOwners.insert(chat.id)
                let reply = try await client.request("turn/start", ["threadId": chat.id, "input": input,
                                                                     "clientUserMessageId": nonce])
                guard let turn = reply["turn"] as? Packet, let id = turn["id"] as? String else { throw TalkError.invalid }
                if !chat.finished.contains(id) { chat.active = id; state(chat, "thinking") }
            }
            if chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) == message { chat.draft = "" }
            chat.put(TalkLine(id: nonce, user: true, text: message))
            remember(chat)
        } catch {
            if chat.active == nil { activeOwners.remove(chat.id) }
            chat.notice = error.localizedDescription
            if chat.active == nil { chat.ready = false }
        }
    }

    func interrupt(_ chat: Conversation) async {
        guard let active = chat.active, !chat.sending else { return }
        chat.sending = true
        defer { chat.sending = false }
        do { _ = try await client.request("turn/interrupt", ["threadId": chat.id, "turnId": active]) }
        catch { chat.notice = error.localizedDescription }
    }

    func state(_ chat: Conversation, _ value: String, _ preview: String = "") {
        onState?(chat.id, value, preview)
    }

    private func handle(_ method: String, _ params: Packet) {
        guard let id = params["threadId"] as? String, let chat = known[id], activeOwners.contains(id) else { return }
        let turn = params["turn"] as? Packet
        let turnID = (params["turnId"] ?? turn?["id"]) as? String
        guard let turnID, !chat.finished.contains(turnID) else { return }
        if method == "turn/started" && chat.sending { chat.active = turnID }
        guard chat.active == turnID else { return }
        switch method {
        case "item/agentMessage/delta":
            guard let part = params["delta"] as? String, let item = params["itemId"] as? String else { return }
            let first = chat.streaming.insert(item).inserted
            if let i = chat.lines.lastIndex(where: { $0.id == item }) { chat.lines[i].text += part }
            else { chat.put(TalkLine(id: item, user: false, text: part)) }
            if first { state(chat, "typing") }
        case "item/completed":
            guard let item = params["item"] as? Packet, item["type"] as? String == "agentMessage",
                  let key = item["id"] as? String, let text = item["text"] as? String else { return }
            chat.put(TalkLine(id: key, user: false, text: text))
            chat.lastReply = text
        case "turn/completed":
            chat.finished.insert(turnID)
            activeOwners.remove(id)
            chat.active = nil
            let status = turn?["status"] as? String
            if status == "completed" {
                if visible && selected === chat { onReply?(chat, chat.lastReply) }
                else { unread.insert(id) }
                state(chat, "reply", String(chat.lastReply.prefix(70)))
            } else {
                chat.notice = status == "interrupted" ? "Stopped." : "Codex could not finish this turn. Review it in Codex."
                state(chat, "idle")
            }
        case "unsupported": chat.notice = "This request needs the Codex app."
        default: break
        }
    }
}
