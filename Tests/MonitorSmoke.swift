// Build separately with Source/ActivityMonitor.swift and Source/CodexFeed.swift.
// Uses only a synthetic reader. No live Codex activity is accessed.
import Foundation

@main
struct MonitorSmoke {
    @MainActor
    static func main() {
        var serial = 0 // Accessed only from the monitor's serial background queue.
        let monitor = ActivityMonitor {
            precondition(!Thread.isMainThread)
            serial += 1
            if serial == 2 { throw NSError(domain: "Synthetic private error", code: 11) }
            return ["sequence": serial]
        }
        func wait(_ done: () -> Bool) {
            let deadline = Date(timeIntervalSinceNow: 4)
            while !done() {
                precondition(Date() < deadline, "Timed out waiting for a refresh")
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }

        monitor.start()
        monitor.start()
        monitor.refresh()
        var replies = 0
        for _ in 1...3 {
            monitor.read { value, error in
                precondition((value as? [String: Int])?["sequence"] == 1 && error == nil)
                replies += 1
            }
        }
        wait { replies == 3 }
        precondition(monitor.attempted && monitor.snapshot?["sequence"] as? Int == 1)

        monitor.refresh()
        monitor.read { value, error in
            precondition(value == nil && error == "Local Codex activity unavailable")
            replies += 1
        }
        wait { replies == 4 }
        precondition(monitor.attempted && monitor.snapshot == nil)

        // Recover by periodic refresh with no dashboard requesting updates.
        wait { monitor.snapshot?["sequence"] as? Int == 3 }
        monitor.read { value, error in
            precondition((value as? [String: Int])?["sequence"] == 3 && error == nil)
            replies += 1
        }
        precondition(replies == 5)
        monitor.refresh()
        monitor.read { value, error in
            precondition(value == nil && error != nil)
            replies += 1
        }
        monitor.stop()
        precondition(replies == 6 && !monitor.attempted && monitor.snapshot == nil)
        monitor.start()
        wait { monitor.attempted }
        precondition(monitor.snapshot?["sequence"] as? Int == 5 && replies == 6)
        monitor.stop()
        print("PASS. Shared reads, offline state, automatic recovery and restart.")

        // All IDs deliberately prefer the same portrait. Existing workers keep
        // their faces as new threads arrive and turns move between rooms.
        func row(_ n: Int, _ status: String) -> [String: String] {
            ["id": String(format: "01900000-0000-7000-8000-%010x0f", n), "status": status]
        }
        func faces(_ source: ActivityMonitor, _ count: Int) -> [Int] {
            wait { (source.snapshot?["agents"] as? [[String: Any]])?.count == count }
            let rows = source.snapshot?["agents"] as? [[String: Any]] ?? []
            let portraits = rows.compactMap { $0["avatar"] as? Int }
            precondition(portraits.count == count && portraits.allSatisfy((0..<16).contains))
            return portraits
        }
        let small = [row(3, "working"), row(2, "collaborating"), row(1, "idle")]
        let moved = [row(0, "working"), row(3, "blocked"), row(2, "idle"), row(1, "stale")]
        var iteration = 0
        let team = ActivityMonitor {
            iteration += 1
            return ["agents": iteration == 1 ? small : moved]
        }
        team.start()
        let initial = faces(team, 3)
        team.refresh()
        let updated = faces(team, 4)
        precondition(Set(updated).count == 4 && Array(updated.dropFirst()) == initial)
        team.stop()
        let reopened = ActivityMonitor { ["agents": Array(small.reversed())] }
        reopened.start()
        precondition(faces(reopened, 3) == Array(initial.reversed()))
        reopened.stop()

        let desks = (0..<13).map { row($0, $0 == 6 ? "blocked" : "working") }
        let lounge = (13..<23).map { row($0, $0.isMultiple(of: 2) ? "idle" : "stale") }
        let office = ActivityMonitor { ["agents": desks + Array(lounge.prefix(3))] }
        office.start()
        precondition(Set(faces(office, 16)).count == 16)
        office.stop()
        let crowded = ActivityMonitor { ["agents": desks + lounge] }
        crowded.start()
        let all = faces(crowded, 23)
        for floor in [Array(0...6) + [13], Array(7...12) + [14, 15], [16, 17, 18], [19, 20, 21], [22]] {
            precondition(Set(floor.map { all[$0] }).count == floor.count)
        }
        crowded.stop()
        print("PASS. Distinct coworker portraits, team changes, restarts and multiple floors.")
    }
}
