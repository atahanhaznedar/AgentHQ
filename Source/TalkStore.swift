import Foundation
import Combine

// Keep form values in the native window, separate from ordinary chat drafts.
// The dashboard receives only the short display cue.
@MainActor
final class AnswerForm: ObservableObject, Identifiable {
    struct Field: Identifiable, Equatable {
        let id, title: String
        let choices: [String]
        let hints: [String]
        let secret, custom: Bool
    }
    enum Route { case request, live, queue }
    let id = UUID()
    let turn, item: String
    let fields: [Field]
    let route: Route
    let requestID: String?
    let respond: ((Packet) throws -> Void)?
    @Published var answers = [String: String]()
    @Published var sending = false
    @Published var error: String?

    init?(turn: String, item: String, questions: [Packet], route: Route, requestID: String? = nil,
          respond: ((Packet) throws -> Void)? = nil) {
        guard !item.isEmpty, !turn.isEmpty, (1...20).contains(questions.count) else { return nil }
        self.turn = turn
        self.item = item
        self.route = route
        self.requestID = requestID
        self.respond = respond
        var parsed = [Field]()
        for (index, q) in questions.enumerated() {
            let rpc = route == .request
            guard let title = q[rpc ? "question" : "title"] as? String, !title.isEmpty else { return nil }
            let key: String
            if rpc {
                guard let field = q["id"] as? String, !field.isEmpty else { return nil }
                key = field
            } else {
                guard let json = try? JSONSerialization.data(withJSONObject: ["request_user_input_async",item,index] as [Any]) else { return nil }
                key = String(decoding: json, as: UTF8.self)
            }
            guard !parsed.contains(where: { $0.id == key }) else { return nil }
            let options = q["options"] as? [Packet] ?? []
            let choices = rpc ? options.compactMap { $0["label"] as? String } : q["options"] as? [String] ?? []
            let hints = options.map { $0["description"] as? String ?? "" }
            let secret = q["isSecret"] as? Bool == true
            guard !secret || rpc, choices.count <= 100, !rpc || choices.count == options.count else { return nil }
            parsed.append(Field(id: key, title: title, choices: choices, hints: hints, secret: secret,
                                custom: !rpc || choices.isEmpty || q["isOther"] as? Bool == true))
        }
        fields = parsed
    }

    var valid: Bool {
        !sending && fields.allSatisfy { field in
            guard let value = answers[field.id], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  field.custom || field.choices.contains(value) else { return false }
            return true
        } && answers.values.reduce(0) { $0 + $1.utf8.count } <= 32000
    }

    func message() throws -> String {
        guard route != .request else { throw TalkError.invalid }
        let entries = fields.map { ["questionItemId": $0.id, "question": $0.title, "answer": answers[$0.id] ?? ""] }
        let data = try JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys])
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return "<send_user_message_question_reply>\n" + json + "\n</send_user_message_question_reply>"
    }

    static func answered(_ text: String) -> [String: String]? {
        let open = "<send_user_message_question_reply>", close = "</send_user_message_question_reply>"
        guard text.hasPrefix(open), let end = text.range(of: close),
              let data = String(text[..<end.lowerBound].dropFirst(open.count)).data(using: .utf8),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [Packet] else { return nil }
        var values = [String: String]()
        for entry in entries {
            if let key = entry["questionItemId"] as? String, let value = entry["answer"] as? String { values[key] = value }
        }
        return values
    }
}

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
    let projectID: String?
    @Published var lines = [TalkLine]()
    @Published var draft = ""
    @Published var notice: String?
    @Published var active: String?
    @Published var external = false
    @Published var heldByCodex = false
    var readOnly = false
    @Published var loading = false
    @Published var sending = false
    @Published var ready = false
    @Published var lastReply = ""
    @Published var forms: [AnswerForm] = []
    @Published var receipt: String?
    var loaded = false
    var finished = Set<String>()
    var streaming = Set<String>()
    var cursor: String?
    @Published var older = false
    @Published var directory: URL?
    var isDraft: Bool { id.hasPrefix("draft-") }
    private var writable: Bool { ready && !loading && !sending && leadID == nil && forms.isEmpty }
    var canSend: Bool { writable && !external }
    var canQueue: Bool { writable && external && active == nil && !isDraft }
    init(id: String, name: String, title: String, leadID: String? = nil, projectID: String? = nil) {
        self.id = id
        self.name = name
        self.title = title
        self.leadID = leadID
        self.projectID = projectID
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
                let display = user ? AnswerForm.answered(text)?.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n") : nil
                return text.isEmpty ? nil : TalkLine(id: id, user: user, text: display ?? text)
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
    @Published private(set) var openingTitle: String?
    var starting: Bool { openingTitle != nil }
    @Published var problem: String?
    var onState: ((String, String, String) -> Void)?
    var isBusyElsewhere: ((String) -> Bool)?
    var externalQuestion: ((String) -> String?)?
    var onForm: ((String, String?, String?) -> Void)?
    var onAnswer: ((String, String) -> Void)?
    @Published private(set) var asking = Set<String>()
    var onReply: ((Conversation, String) -> Void)?
    var approve: ((Conversation, String, @escaping (Bool) -> Void) -> Void)?
    var visible = false
    private let defaults: UserDefaults?
    private var known: [String: Conversation] = [:]
    private var activeOwners = Set<String>()

    private let chatDirectory: URL

    init(client: CodexClient, defaults: UserDefaults? = nil, chatDirectory: URL? = nil) {
        self.chatDirectory = chatDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgentHQ/Chats", isDirectory: true)
        self.client = client
        self.defaults = defaults
        client.event = { [weak self] in self?.handle($0, $1) }
        client.question = { [weak self] params, key, respond in
            guard let self, let id = params["threadId"] as? String, let chat = self.known[id],
                  self.activeOwners.contains(id), let turn = params["turnId"] as? String, chat.active == turn,
                  let item = params["itemId"] as? String, let list = params["questions"] as? [Packet],
                  let form = AnswerForm(turn: turn, item: item, questions: list, route: .request,
                                        requestID: key, respond: respond) else { return false }
            self.present(form, in: chat)
            return true
        }
        client.disconnected = { [weak self] in
            guard let self else { return }
            for chat in self.sessions where !chat.isDraft {
                chat.loaded = false
                chat.ready = false
                chat.active = nil
                self.clearForms(chat)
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
                self?.state(chat, "approvalResolved")
                self?.state(chat, chat.active == nil ? "idle" : "thinking")
            }
        }
        for id in (defaults?.stringArray(forKey: "TalkThreads") ?? []).prefix(12) where UUID(uuidString: id) != nil {
            let chat = register(id, "Codex " + id.suffix(4).uppercased(), "Recent conversation")
            chat.readOnly = defaults?.stringArray(forKey: "TalkReadOnlyThreads")?.contains(id) == true
        }
    }

    @discardableResult
    private func register(_ id: String, _ name: String, _ title: String, _ lead: String? = nil,
                          projectID: String? = nil) -> Conversation {
        if let chat = known[id] { return chat }
        let chat = Conversation(id: id, name: name, title: title, leadID: lead, projectID: projectID)
        sessions.append(chat)
        known[id] = chat
        return chat
    }

    // A blank composer is purely local until the user sends its first message.
    func compose() {
        guard !starting else { return }
        sessions.removeAll { $0.isDraft && !$0.sending && $0.draft.isEmpty && $0.directory == nil }
        let draft = Conversation(id: "draft-" + UUID().uuidString, name: "Codex", title: "New chat")
        draft.ready = true
        sessions.append(draft)
        select(draft)
    }

    func select(_ chat: Conversation) {
        if let old = selected, old !== chat, old.active == nil { state(old, "idle") }
        selected = chat
        unread.remove(chat.id)
        problem = nil
        guard !chat.isDraft else { return }
        state(chat, chat.active == nil ? "chat" : "thinking")
        if (!chat.ready || !chat.loaded || externalQuestion?(chat.id) != nil) && !chat.loading && chat.active == nil {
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
        let message = "For \(agent.name): " + agent.draft
        if !agent.draft.isEmpty || chat.draft.isEmpty {
            if !chat.draft.hasSuffix(message) {
                chat.draft += (chat.draft.isEmpty ? "" : "\n\n") + message
            }
            agent.draft = ""
        }
        select(chat)
    }

    private func remember(_ chat: Conversation) {
        guard chat.leadID == nil, let defaults else { return }
        let old = defaults.stringArray(forKey: "TalkThreads") ?? []
        let recent = [chat.id] + old.filter { $0 != chat.id }.prefix(11)
        defaults.set(recent, forKey: "TalkThreads")
        defaults.set(recent.filter { known[$0]?.readOnly == true }, forKey: "TalkReadOnlyThreads")
    }

    func newChat(directory: URL, readOnly: Bool = false) async {
        guard !starting else { return }
        openingTitle = directory.lastPathComponent
        _ = await createChat(directory: directory, readOnly: readOnly)
    }

    /// Reserve the launch synchronously so a double click cannot start two threads.
    /// Keep old drafts in their conversations, with no active composer on failure.
    func startProject(id: String, name: String, directory: URL, onCreated: @escaping (String) -> Void) -> Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var folder: ObjCBool = false
        guard !starting, !id.isEmpty, !title.isEmpty, directory.isFileURL,
              FileManager.default.fileExists(atPath: directory.path, isDirectory: &folder), folder.boolValue,
              FileManager.default.isReadableFile(atPath: directory.path),
              FileManager.default.isExecutableFile(atPath: directory.path) else { return false }
        openingTitle = title
        if let old = selected, old.active == nil { state(old, "idle") }
        selected = nil
        problem = nil
        Task {
            if let threadID = await createChat(directory: directory, readOnly: false, projectID: id) {
                onCreated(threadID)
            }
        }
        return true
    }

    private func createChat(directory: URL, readOnly: Bool, projectID: String? = nil) async -> String? {
        defer { openingTitle = nil }
        do {
            let chat = try await makeThread(directory: directory, title: openingTitle ?? directory.lastPathComponent,
                                            readOnly: readOnly, projectID: projectID)
            select(chat)
            return chat.id
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    private func makeThread(directory: URL, title: String, readOnly: Bool, projectID: String? = nil) async throws -> Conversation {
        // The desktop activity index omits an unclassified app-server session.
        // Stable thread/start accepts cwd. AgentHQ binds the returned UUID locally.
        var params: Packet = ["cwd": directory.path, "ephemeral": false, "threadSource": "user"]
        if readOnly { params["sandbox"] = "read-only" }
        let reply = try await client.request("thread/start", params)
        guard let thread = reply["thread"] as? Packet, let id = thread["id"] as? String,
              UUID(uuidString: id) != nil, known[id] == nil else { throw TalkError.invalid }
        if projectID != nil || thread["cwd"] != nil || reply["cwd"] != nil {
            let expected = directory.resolvingSymlinksInPath().standardizedFileURL.path
            let roots = [reply["cwd"], thread["cwd"]].compactMap { $0 as? String }
            guard !roots.isEmpty, roots.allSatisfy({
                $0.hasPrefix("/") && URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path == expected
            }), projectID == nil || (thread["projectId"] as? String ?? projectID) == projectID else {
                throw TalkError.server(-1, "Codex returned a different project or folder. Check the folder and try again.")
            }
        }
        let chat = register(id, "Codex " + id.suffix(4).uppercased(), title, projectID: projectID)
        chat.readOnly = readOnly
        chat.loaded = true
        chat.ready = true
        return chat
    }

    private func present(_ form: AnswerForm, in chat: Conversation) {
        guard !chat.forms.contains(where: { $0.item == form.item && $0.turn == form.turn }) else { return }
        chat.receipt = nil
        chat.forms.append(form)
        updateCue(chat)
    }

    private func clearForms(_ chat: Conversation) {
        guard !chat.forms.isEmpty else { return }
        chat.forms.removeAll()
        updateCue(chat)
    }

    private func updateCue(_ chat: Conversation) {
        if let form = chat.forms.first {
            asking.insert(chat.id)
            if form.route != .queue {
                let field = form.fields[0]
                onForm?(chat.id, form.item, field.secret ? "Private question in Chat" : field.title)
            }
        } else {
            asking.remove(chat.id)
            onForm?(chat.id, nil, nil)
        }
    }

    private func pendingForm(_ turn: Packet?, item: String) -> AnswerForm? {
        guard let turn, let id = turn["id"] as? String, let items = turn["items"] as? [Packet],
              let prompt = items.first(where: { $0["id"] as? String == item && $0["type"] as? String == "agentMessage" }),
              let list = prompt["questions"] as? [Packet],
              let form = AnswerForm(turn: id, item: item, questions: list, route: .queue) else { return nil }
        let texts = items.filter { $0["type"] as? String == "userMessage" }.flatMap { $0["content"] as? [Packet] ?? [] }
        return hasAnswer(texts, for: form) ? nil : form
    }

    private func hasAnswer(_ inputs: [Packet], for form: AnswerForm) -> Bool {
        inputs.contains { input in
            guard let text = input["text"] as? String, let answers = AnswerForm.answered(text) else { return false }
            return form.fields.contains { answers[$0.id] != nil }
        }
    }

    private func alreadyQueued(_ form: AnswerForm, in chat: Conversation) async throws -> Bool {
        let reply = try await client.request("thread/queue/list", ["threadId": chat.id, "limit": 100])
        guard let entries = reply["data"] as? [Packet], reply["nextCursor"] as? String == nil else { throw TalkError.invalid }
        return hasAnswer(entries.flatMap { $0["input"] as? [Packet] ?? [] }, for: form)
    }

    func submit(_ form: AnswerForm, in chat: Conversation) async {
        guard selected === chat, chat.forms.first === form, form.valid, !chat.sending, !chat.loading,
              chat.leadID == nil, known[chat.id] === chat else { return }
        form.error = nil
        form.sending = true
        do {
            if form.route == .queue {
                guard chat.external, chat.active == nil, externalQuestion?(chat.id) == form.item else { throw TalkError.unavailable }
                if try await !alreadyQueued(form, in: chat) {
                    let current = try await history(chat)
                    guard let fresh = pendingForm(current.latest, item: form.item), fresh.turn == form.turn,
                          fresh.fields == form.fields, chat.forms.first === form,
                          externalQuestion?(chat.id) == form.item else { throw TalkError.unavailable }
                    try await enqueue(form.message(), for: chat, nonce: form.id.uuidString.lowercased())
                }
                chat.receipt = "Answer queued in Codex for the next turn. The current turn is still running."
            } else {
                guard activeOwners.contains(chat.id), chat.active == form.turn else { throw TalkError.unavailable }
                if let respond = form.respond {
                    try respond(["answers":form.answers.mapValues { ["answers":[$0]] }])
                    // A JSON-RPC response has no reply of its own. Wait for serverRequest/resolved.
                    return
                }
                let input: [Packet] = [["type":"text", "text":try form.message()]]
                let reply = try await client.request("turn/steer", ["threadId":chat.id, "expectedTurnId":form.turn,
                                                "input":input, "clientUserMessageId":form.id.uuidString.lowercased()])
                guard reply["turnId"] as? String == form.turn else { throw TalkError.invalid }
                guard chat.forms.first === form else { return }
                chat.put(TalkLine(id:form.id.uuidString, user:true,
                                  text:form.fields.compactMap { form.answers[$0.id] }.joined(separator:"\n")))
                chat.receipt = "Answer sent to this turn."
            }
            onAnswer?(chat.id, form.item)
            chat.forms.removeAll { $0 === form }
            updateCue(chat)
        } catch {
            form.sending = false
            form.error = error.localizedDescription
        }
    }

    private func history(_ chat: Conversation, cursor: String? = nil) async throws -> (lines: [TalkLine], busy: Bool, cursor: String?, latest: Packet?) {
        var parameters: Packet = ["threadId": chat.id, "itemsView": "full", "sortDirection": "desc", "limit": 10]
        if let cursor { parameters["cursor"] = cursor }
        let page = try await client.request("thread/turns/list", parameters)
        guard let turns = page["data"] as? [Packet] else { throw TalkError.invalid }
        let busy = turns.first?["status"] as? String == "inProgress"
        return (Conversation.transcript(turns), busy, page["nextCursor"] as? String, turns.first)
    }

    func refresh(_ chat: Conversation, older: Bool = false, polling: Bool = false) async {
        guard !chat.isDraft, !chat.loading, !chat.sending, chat.active == nil, chat.forms.first?.sending != true else { return }
        if !polling { chat.loading = true }
        defer { if !polling { chat.loading = false } }
        do {
            let page = try await history(chat, cursor: older ? chat.cursor : nil)
            if polling && (Task.isCancelled || chat.loading || chat.sending || !chat.external || !chat.forms.isEmpty) { return }
            if older {
                let ids = Set(chat.lines.map(\.id))
                chat.lines = page.lines.filter { !ids.contains($0.id) } + chat.lines
            } else {
                if polling, let first = page.lines.first, let index = chat.lines.firstIndex(where: { $0.id == first.id }) {
                    chat.lines.replaceSubrange(index..., with: page.lines)
                } else { chat.lines = page.lines }
                chat.external = page.busy || isBusyElsewhere?(chat.id) == true
                if chat.external, chat.leadID == nil, let key = externalQuestion?(chat.id),
                   let form = pendingForm(page.latest, item: key) {
                    if chat.forms.first?.item != key || chat.forms.first?.turn != form.turn {
                        clearForms(chat)
                        if (try? await alreadyQueued(form, in: chat)) == true {
                            chat.receipt = "Answer already queued in Codex for the next turn."
                            onAnswer?(chat.id, form.item)
                        } else { present(form, in: chat) }
                    }
                } else {
                    clearForms(chat)
                    if !chat.external { chat.receipt = nil }
                }
                chat.ready = true
            }
            if !polling {
                chat.cursor = page.cursor
                chat.older = page.cursor != nil
                chat.notice = chat.heldByCodex && !chat.external ? TalkError.owned.localizedDescription : nil
            }
        } catch {
            if polling { return }
            if !older { chat.ready = false }
            chat.notice = error.localizedDescription
        }
    }

    private func sendFirst(_ draft: Conversation, message: String) async throws {
        guard sessions.contains(where: { $0 === draft }) else { return }
        let directory = draft.directory ?? chatDirectory
        if draft.directory == nil {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let title = String(message.prefix(54)).replacingOccurrences(of: "\n", with: " ")
        let chat = try await makeThread(directory: directory, title: title, readOnly: draft.directory == nil)
        chat.draft = draft.draft
        chat.directory = draft.directory
        sessions.removeAll { $0 === draft }
        if selected === draft { select(chat) }
        await send(chat)
    }

    // A loaded, idle desktop thread can still be locked for writing. Never
    // take over the writer or silently deliver a message to another thread.
    func continueInNewChat(_ original: Conversation) async {
        guard selected === original, original.heldByCodex, original.canSend, original.active == nil,
              known[original.id] === original else { return }
        original.sending = true
        defer { original.sending = false }
        do {
            let reply = try await client.request("thread/fork", [
                "threadId": original.id, "threadSource": "user", "excludeTurns": true,
                "sandbox": "read-only", "deferGoalContinuation": true
            ])
            guard let thread = reply["thread"] as? Packet, let id = thread["id"] as? String,
                  UUID(uuidString: id) != nil, known[id] == nil else { throw TalkError.invalid }
            let copy = register(id, "Codex " + id.suffix(4).uppercased(), "Copy · " + original.title)
            copy.readOnly = true
            copy.loaded = true
            copy.draft = original.draft
            original.draft = ""
            remember(copy)
            await refresh(copy)
            if copy.ready { copy.receipt = "History copied. Review your draft and press Send." }
            if selected === original { select(copy) }
            else { unread.insert(id) }
        } catch { original.notice = error.localizedDescription }
    }

    private func enqueue(_ text: String, for chat: Conversation, nonce: String) async throws {
        let input: [Packet] = [["type":"text", "text":text]]
        let reply = try await client.request("thread/queue/add", ["threadId":chat.id, "input":input,
                                                                 "clientUserMessageId":nonce])
        guard let queued = reply["queuedSubmission"] as? Packet,
              queued["clientUserMessageId"] as? String == nonce else { throw TalkError.invalid }
    }

    func queueMessage(_ chat: Conversation) async {
        let message = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard chat.canQueue, selected === chat, known[chat.id] === chat,
              !message.isEmpty, message.utf8.count <= 32000 else { return }
        chat.sending = true
        chat.notice = nil
        defer { chat.sending = false }
        do {
            let page = try await history(chat)
            guard page.busy || isBusyElsewhere?(chat.id) == true else {
                chat.external = false
                chat.notice = "The turn finished. Review your message and press Send."
                return
            }
            guard externalQuestion?(chat.id) == nil else { throw TalkError.unavailable }
            try await enqueue(message, for: chat, nonce: UUID().uuidString.lowercased())
            chat.receipt = "Queued for the next turn · " + String(message.prefix(80))
            if chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) == message { chat.draft = "" }
            remember(chat)
        } catch { chat.notice = error.localizedDescription }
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
            if chat.isDraft {
                try await sendFirst(chat, message: message)
                return
            }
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
                        var params: Packet = ["threadId": chat.id, "excludeTurns": true]
                        if chat.readOnly { params["sandbox"] = "read-only" }
                        let reply: Packet
                        do {
                            reply = try await client.request("thread/resume", params)
                        } catch TalkError.owned {
                            chat.heldByCodex = true
                            chat.notice = TalkError.owned.localizedDescription
                            return
                        }
                        chat.heldByCodex = false
                        guard let thread = reply["thread"] as? Packet, thread["id"] as? String == chat.id,
                              (thread["status"] as? Packet)?["type"] as? String != "active"
                        else { throw TalkError.busy }
                        chat.loaded = true
                    }
                }
                chat.lastReply = ""
                chat.receipt = nil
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
            if chat.active == nil && !chat.isDraft && !chat.external { chat.ready = false }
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
        if !chat.isDraft { onState?(chat.id, value, preview) }
    }

    private func handle(_ method: String, _ params: Packet) {
        guard let id = params["threadId"] as? String, let chat = known[id], activeOwners.contains(id) else { return }
        if method == "serverRequest/resolved", let request = params["requestId"],
           let form = chat.forms.first(where: { $0.requestID == CodexClient.requestKey(request) }) {
            chat.receipt = form.sending ? "Question resolved by Codex." : "This question is no longer pending."
            onAnswer?(chat.id, form.item)
            chat.forms.removeAll { $0 === form }
            updateCue(chat)
            return
        }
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
            if let questions = item["questions"] as? [Packet],
               let form = AnswerForm(turn:turnID, item:key, questions:questions, route:.live) {
                present(form, in:chat)
            }
            chat.put(TalkLine(id: key, user: false, text: text))
            chat.lastReply = text
        case "turn/completed":
            clearForms(chat)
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
