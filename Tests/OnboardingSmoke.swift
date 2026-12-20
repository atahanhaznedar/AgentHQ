// Invoked by test_onboarding.py only. Refuse to start a monitor outside the synthetic home.
import Combine
import Foundation

@main
struct OnboardingSmoke {
    @MainActor
    static func main() throws {
        let files = FileManager.default
        let args = CommandLine.arguments
        guard args.count == 3 else { exit(2) }
        let root = URL(fileURLWithPath: args[1], isDirectory: true)
        let home = root.appendingPathComponent("User")
        let profile = home.appendingPathComponent(".codex")
        let mode = args[2]
        let override = ProcessInfo.processInfo.environment["CODEX_HOME"]
        guard root.lastPathComponent.hasPrefix("AgentHQ onboarding "),
              files.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path == home.resolvingSymlinksInPath().path,
              override == (mode == "override" ? root.appendingPathComponent("bravo").path : nil)
        else {
            print("Refusing to read outside the temporary user profile.")
            exit(2)
        }

        let monitor = ActivityMonitor()
        var updates = 0
        let changes = monitor.$snapshot.dropFirst().sink { _ in updates += 1 }
        defer { changes.cancel(); monitor.stop() }

        // Wait for the next scheduled read, including repeated unavailable results.
        // No refresh button, app restart or synthetic reader is involved.
        func next(_ expected: [String]?) {
            let count = updates
            let deadline = Date().addingTimeInterval(8)
            while updates == count {
                precondition(Date() < deadline, "Missing automatic refresh")
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            precondition(monitor.attempted)
            let projects = monitor.snapshot?["projects"] as? [[String: Any]]
            precondition(projects?.compactMap { $0["name"] as? String } == expected,
                         "Unexpected profile on read \(updates) in \(mode)")
            let agents = monitor.snapshot?["agents"] as? [[String: Any]]
            precondition(agents?.count == expected?.count)
            if expected?.count == 1 {
                precondition(agents?.first?["status"] as? String == "working")
                precondition(agents?.first?["task"] as? String == expected?.first)
            }
        }

        monitor.start()
        if mode == "fresh" {
            next(nil)
            precondition(!files.fileExists(atPath: profile.path))
            try files.createDirectory(at: profile, withIntermediateDirectories: false)
            try files.copyItem(at: root.appendingPathComponent("alpha/state_5.sqlite"),
                               to: profile.appendingPathComponent("state_5.sqlite"))
            next(nil)
            let history = profile.appendingPathComponent("thread_history_1.sqlite")
            precondition(!files.fileExists(atPath: history.path))
            try Data("Unsupported history".utf8).write(to: history)
            next(nil)
            try files.moveItem(at: profile, to: root.appendingPathComponent("incompatible"))
            try files.copyItem(at: root.appendingPathComponent("empty"), to: profile)
            next([])
            try files.moveItem(at: profile, to: root.appendingPathComponent("unused"))
            try files.copyItem(at: root.appendingPathComponent("alpha"), to: profile)
            next(["Alpha"])
            print("PASS. Missing, partial and incompatible indexes recovered automatically. No indexes created by AgentHQ.")
        } else {
            next([mode == "override" ? "Bravo" : "Alpha"])
            print("PASS. Independent profile selection on", mode)
        }
    }
}
