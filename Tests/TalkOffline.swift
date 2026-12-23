// Build alongside TalkStore and CodexClient. This executable doubles as a local stdio fixture.
import Foundation

@main @MainActor
struct TalkOffline {
    static let id = "11111111-2222-4333-8444-555555555555"
    static let projectThread = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    static let root = Bundle.main.executableURL!.deletingLastPathComponent()

    static func fixture() {
        func send(_ packet: Packet) {
            let bytes = try! JSONSerialization.data(withJSONObject: packet)
            FileHandle.standardOutput.write(bytes + Data([10]))
        }
        let turn = "turn-a"
        var starts = 0
        var threadStarts = 0
        while let line = readLine(), let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Packet {
            guard let request = json["id"] else { continue }
            let params = json["params"] as? Packet ?? [:]
            var result: Packet = [:]
            let method = json["method"] as? String
            if request as? String == "form" && method == nil {
                let result = json["result"] as! Packet
                let values = result["answers"] as! [String:[String:[String]]]
                precondition(values == ["color":["answers":["Blue"]], "word":["answers":["example"]]])
                send(["method":"serverRequest/resolved", "params":["threadId":id, "requestId":"form"]])
                continue
            }
            // After launching from a floor, no turn, resume or history request is expected.
            if threadStarts > 0 && method != "thread/start" { exit(9) }
            switch method {
            case "initialize": break
            case "thread/start":
                threadStarts += 1
                // macOS may spell the same temporary folder /tmp or /private/tmp.
                let requested = URL(fileURLWithPath: params["cwd"] as! String)
                precondition(requested.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path)
                precondition(params["threadSource"] as? String == "user")
                precondition(params["ephemeral"] as? Bool == false && params.count == 3)
                var thread: Packet = ["id": projectThread, "cwd": root.path]
                switch threadStarts {
                case 1: break
                case 2: thread["id"] = UUID().uuidString; thread["cwd"] = "/wrong/folder"
                case 3: thread["id"] = UUID().uuidString; thread["projectId"] = "elsewhere"
                case 4: thread["id"] = "invalid"
                case 5: thread["id"] = id
                default: exit(10)
                }
                result = ["thread": thread, "cwd": root.path]
            case "thread/turns/list":
                let item: Packet = ["type": "agentMessage", "id": "public", "text": "Test reply"]
                let privateItem: Packet = ["type": "reasoning", "id": "hidden", "text": "Private"]
                result["data"] = [["status": "completed", "items": [item, privateItem]]]
            case "thread/resume": result = ["thread": ["id": id]]
            case "turn/start":
                starts += 1
                precondition(starts == 1 && params["threadId"] as? String == id)
                result = ["turn": ["id": turn]]
            case "turn/steer":
                precondition(params["expectedTurnId"] as? String == turn)
                result = ["turnId": turn]
                let fields: [Packet] = [
                    ["id":"color", "question":"Which color?", "isOther":false,
                     "options":[["label":"Blue", "description":"Ocean"]]],
                    ["id":"word", "question":"Private entry", "isSecret":true]
                ]
                let question: Packet = ["threadId":id, "turnId":turn, "itemId":"prompt", "questions":fields]
                send(["method":"item/tool/requestUserInput", "id":"form", "params":question])
                send(["method":"serverRequest/resolved", "params":["threadId":id, "requestId":"unrelated"]])
            case "turn/interrupt":
                precondition(params["turnId"] as? String == turn)
                let end: Packet = ["threadId": id, "turn": ["id": turn, "status": "interrupted"]]
                send(["method": "turn/completed", "params": end])
            default: exit(8)
            }
            send(["result": result, "id": request])
        }
    }

    static func main() async {
        if CommandLine.arguments.contains("--stdio") { fixture(); return }
        let unavailable = TalkStore(client: CodexClient(executable: root.appendingPathComponent("missing-cli")),
                                    chatDirectory: root)
        unavailable.compose()
        unavailable.compose()
        let draft = unavailable.selected!
        precondition(draft.canSend && draft.directory == nil && unavailable.sessions.count == 1)
        draft.draft = "Keep this draft"
        unavailable.compose()
        precondition(unavailable.sessions.count == 2)
        unavailable.select(draft)
        await unavailable.send(draft)
        precondition(draft.canSend && draft.notice != nil && draft.draft == "Keep this draft")
        print("PASS blank composer works offline, failed start preserves draft")
        let client = CodexClient(executable: Bundle.main.executableURL!)
        let store = TalkStore(client: client)
        defer { client.close() }
        var busy = true
        store.isBusyElsewhere = { _ in busy }
        store.open(id: id, name: "Test", title: "Test")
        let main = store.selected!
        try? await Task.sleep(nanoseconds: 50_000_000)
        while main.loading { try? await Task.sleep(nanoseconds: 10_000_000) }
        precondition(main.ready && !main.canSend && main.lines.count == 1 && main.lines[0].text == "Test reply")
        main.draft = "Hold this draft"
        await store.send(main)
        precondition(main.draft == "Hold this draft" && main.active == nil)
        print("PASS external session guarded and private events excluded")
        precondition(main.canQueue)
        busy = false
        await store.queueMessage(main)
        precondition(main.canSend && main.draft == "Hold this draft" && main.notice != nil)
        await store.refresh(main)
        precondition(main.canSend)
        let first = Task { await store.send(main) }
        let double = Task { await store.send(main) }
        await first.value
        await double.value
        precondition(main.active == "turn-a" && main.draft.isEmpty && main.lines.count == 2)
        main.draft = "Adjustment"
        await store.send(main)
        precondition(main.draft.isEmpty && main.lines.count == 3)
        guard let form = main.forms.first else { fatalError("Missing server question") }
        precondition(form.route == .request && form.fields[1].secret && !main.canSend)
        form.answers = ["color":"Unknown", "word":"example"]
        precondition(!form.valid)
        form.answers["color"] = "Blue"
        await store.submit(form, in:main)
        await store.submit(form, in:main)
        for _ in 0..<100 where !main.forms.isEmpty { try? await Task.sleep(nanoseconds:10_000_000) }
        precondition(main.forms.isEmpty && main.receipt == "Question resolved by Codex.")
        precondition(main.lines.count == 3 && main.active == "turn-a" && main.canSend)
        print("PASS matching native response, secret field, resolution and unrelated request guards")
        await store.interrupt(main)
        precondition(main.active == nil && main.notice == "Stopped.")
        print("PASS duplicate send guard, targeted steering and interrupt")
        store.open(id: UUID().uuidString, name: "Delegate", title: "Test", lead: id)
        let delegate = store.selected!
        delegate.draft = "Please review"
        precondition(!delegate.canSend)
        store.route(delegate)
        precondition(store.selected === main && main.draft == "For Delegate: Please review" && main.active == nil)
        print("PASS lead routing creates an editable draft without sending")
        var created: [String] = []
        func launch(_ directory: URL? = nil) -> Bool {
            store.startProject(id: "studio", name: "Fieldwork Studio", directory: directory ?? root) { created.append($0) }
        }
        func waitForStart() async {
            for _ in 0..<500 where store.starting { try? await Task.sleep(nanoseconds: 10_000_000) }
            precondition(!store.starting)
        }
        precondition(!launch(Bundle.main.executableURL!) && store.selected === main)
        precondition(launch() && store.openingTitle == "Fieldwork Studio" && store.selected == nil)
        precondition(!launch())
        await waitForStart()
        guard let project = store.selected else { fatalError(store.problem ?? "Missing new project conversation") }
        precondition(created == [projectThread] && project.id == projectThread && project.projectID == "studio")
        precondition(project.title == "Fieldwork Studio" && project.canSend && project.active == nil)
        precondition(project.draft.isEmpty && project.lines.isEmpty && store.problem == nil)
        precondition(main.draft == "For Delegate: Please review")
        project.draft = "Unsent project draft"
        let sessionCount = store.sessions.count
        for _ in 0..<4 {
            precondition(launch())
            await waitForStart()
            precondition(store.selected == nil && store.problem != nil && created == [projectThread])
            precondition(store.sessions.count == sessionCount && project.draft == "Unsent project draft")
        }
        print("PASS project root, single empty chat handoff, draft preservation and mismatched reply guards")
        let missing = CodexClient(executable: URL(fileURLWithPath: "/missing/agenthq-test"))
        do { _ = try await missing.request("thread/loaded/list"); fatalError() }
        catch TalkError.missing { print("PASS missing CLI remains an error") }
        catch { fatalError() }
    }
}
