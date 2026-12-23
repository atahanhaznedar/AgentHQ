// Run only under test_questions.py with a fresh CODEX_HOME and loopback provider.
import Foundation

@main @MainActor
struct Questions {
    static func main() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let root = env["CODEX_HOME"], env["AGENTHQ_FIXTURE"] == root,
              let cli = env["FIXTURE_CLI"], !root.isEmpty else { exit(2) }
        let folder = URL(fileURLWithPath: root)
        let a = CodexClient(executable:URL(fileURLWithPath:cli), directory:folder)
        let b = CodexClient(executable:URL(fileURLWithPath:cli), directory:folder)
        defer { a.close(); b.close() }
        let owner = TalkStore(client:a), other = TalkStore(client:b)
        var cues = [String]()
        owner.onForm = { _, key, _ in cues.append(key ?? "resolved") }
        await owner.newChat(directory:folder, readOnly:true)
        guard let chat = owner.selected else { fatalError(owner.problem ?? "No chat") }
        chat.draft = "Test the form"
        await owner.send(chat)
        for _ in 0..<150 where chat.forms.isEmpty { try await Task.sleep(nanoseconds:40_000_000) }
        guard let form = chat.forms.first else { fatalError(chat.notice ?? "Missing prompt") }
        precondition(form.route == .live && form.fields.count == 2 && !form.valid && !chat.canSend)
        chat.draft = "My existing draft"
        form.answers[form.fields[0].id] = "A"
        await owner.submit(form, in:chat)
        precondition(!form.sending && !form.valid)
        form.answers[form.fields[1].id] = "İstanbul <draft>"
        let body = try form.message()
        precondition(AnswerForm.answered(body) == form.answers)
        if env["MODE"] == "queue" {
            other.isBusyElsewhere = { _ in true }
            var key: String? = form.item
            other.externalQuestion = { _ in key }
            other.open(id:chat.id, name:"Fixture", title:"Queue")
            let copy = other.selected!
            for _ in 0..<100 where copy.forms.isEmpty { try await Task.sleep(nanoseconds:40_000_000) }
            guard let external = copy.forms.first else { fatalError(copy.notice ?? "Missing external form") }
            precondition(external.route == .queue && external.turn == form.turn)
            external.answers = form.answers
            key = "changed"
            await other.submit(external, in:copy)
            precondition(external.error != nil && external.answers == form.answers)
            key = form.item
            await other.submit(external, in:copy)
            await other.submit(external, in:copy)
            guard copy.forms.isEmpty else { fatalError(external.error ?? "Still queued") }
            await other.refresh(copy)
            precondition(copy.forms.isEmpty && copy.receipt?.contains("already queued") == true)
            let queue = try await a.request("thread/queue/list", ["threadId":chat.id])
            let rows = queue["data"] as! [Packet]
            precondition(rows.count == 1 && (rows[0]["input"] as! [Packet])[0]["text"] as? String == body)
            precondition(chat.active == form.turn && !chat.forms.isEmpty)
            print("PASS. Separate owner, stale question rejected, one queued answer, duplicate suppressed.")
        } else {
            await owner.submit(form, in:chat)
            await owner.submit(form, in:chat)
            guard chat.forms.isEmpty else { fatalError(form.error ?? "Still pending") }
            precondition(chat.draft == "My existing draft" && chat.active == form.turn)
            precondition(cues == ["call_test","resolved"])
            print("PASS. Real app-server question, options, multi-field answer, same turn and draft preserved.")
        }
        try Data().write(to: folder.appendingPathComponent("finish"))
        var delivered = false
        for _ in 0..<90 {
            let page = try await a.request("thread/turns/list", ["threadId":chat.id, "itemsView":"full", "sortDirection":"desc"])
            if let turn = (page["data"] as? [Packet])?.first, let items = turn["items"] as? [Packet],
               items.contains(where: { ($0["content"] as? [Packet])?.first?["text"] as? String == body }) {
                precondition((turn["id"] as? String == form.turn) == (env["MODE"] == "live"))
                delivered = true
                break
            }
            try await Task.sleep(nanoseconds:60_000_000)
        }
        precondition(delivered, "The original server never received the answer")
        print("PASS. Verified the answer in the receiving thread and expected turn.")
        await owner.interrupt(chat)
    }
}
