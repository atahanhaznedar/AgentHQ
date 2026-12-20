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
        var iteration = 0
        let colors = ActivityMonitor {
            iteration += 1
            let ids = iteration == 1 ? ["a", "b", "c"] : ["new", "a", "b", "c"]
            return ["agents": ids.map { ["id": $0, "status": "working"] }]
        }
        func palette() -> [Int] {
            let rows = colors.snapshot?["agents"] as? [[String: Any]] ?? []
            return rows.compactMap { $0["avatar"] as? Int }
        }
        colors.start()
        wait { palette().count == 3 }
        let initial = palette()
        colors.refresh()
        wait { palette().count == 4 }
        precondition(Set(palette()).count == 4 && Array(palette().dropFirst()) == initial)
        colors.stop()
        print("PASS. Existing avatar colors survived a new lead.")
        print("PASS. Shared reads, offline state, automatic recovery and restart.")
    }
}
