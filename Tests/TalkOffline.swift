// Build alongside TalkStore and CodexClient. This executable doubles as a local stdio fixture.
import Foundation

@main @MainActor
struct TalkOffline {
    static let id = "11111111-2222-4333-8444-555555555555"

    static func fixture() {
        func send(_ packet: Packet) {
            let bytes = try! JSONSerialization.data(withJSONObject: packet)
            FileHandle.standardOutput.write(bytes + Data([10]))
        }
        let turn = "turn-a"
        var starts = 0
        while let line = readLine(), let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Packet {
            guard let request = json["id"] else { continue }
            let params = json["params"] as? Packet ?? [:]
            var result: Packet = [:]
            switch json["method"] as? String {
            case "initialize": break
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
        let client = CodexClient(executable: Bundle.main.executableURL)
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
        busy = false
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
        let missing = CodexClient(executable: URL(fileURLWithPath: "/missing/agenthq-test"))
        do { _ = try await missing.request("thread/loaded/list"); fatalError() }
        catch TalkError.missing { print("PASS missing CLI remains an error") }
        catch { fatalError() }
    }
}
