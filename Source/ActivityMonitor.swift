import Combine
import Foundation
import class AppKit.NSWorkspace

/// The menu and the dashboard share one reader, even when both are visible.
@MainActor
final class ActivityMonitor: ObservableObject {
    @Published private(set) var snapshot: [String: Any]?
    @Published private(set) var attempted = false

    private typealias Reply = (Any?, String?) -> Void
    private let queue = DispatchQueue(label: "local.agenthq.reader", qos: .utility)
    private let fetch: () throws -> [String: Any]
    private var timer: AnyCancellable?
    private var wake: AnyCancellable?
    private var waiting: [Reply] = []
    private var reading = false
    private var generation = 0
    private var avatars: [String: Int] = [:]

    init(fetch: @escaping () throws -> [String: Any] = { try CodexFeed().snapshot() }) {
        self.fetch = fetch
    }

    func start() {
        guard timer == nil else { return }
        // Common mode keeps the count moving while tracking a menu or scrolling.
        timer = Timer.publish(every: 2, tolerance: 0.1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refresh() }
        wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.invalidate()
                self?.refresh()
            }
        refresh()
    }

    func stop() {
        timer = nil
        wake = nil
        invalidate()
        deliver()
    }

    // Do not publish a result that started before sleep or a previous run.
    private func invalidate() {
        generation += 1
        reading = false
        attempted = false
        snapshot = nil
    }

    func refresh() {
        guard timer != nil, !reading else { return }
        reading = true
        queue.async { [weak self, fetch, generation] in
            let result = try? fetch()
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.reading = false
                if !self.attempted { self.attempted = true }
                self.snapshot = result.map(self.assignAvatars)
                self.deliver()
            }
        }
    }

    /// Keep a worker's color across refreshes and between the two views.
    /// Each floor in the dashboard has seven active desks and eight robot skins.
    private func assignAvatars(_ snapshot: [String: Any]) -> [String: Any] {
        guard var rows = snapshot["agents"] as? [[String: Any]] else { return snapshot }
        var current: [String: Int] = [:]
        let active = rows.indices.filter {
            let status = rows[$0]["status"] as? String
            return status == "working" || status == "collaborating"
        }
        for start in stride(from: 0, to: active.count, by: 7) {
            let floor = active[start..<min(start + 7, active.count)]
            var used = Set<Int>()
            // Reserve existing colors before assigning a newly active lead.
            for i in floor {
                guard let id = rows[i]["id"] as? String, let old = avatars[id],
                      used.insert(old).inserted else { continue }
                current[id] = old
                rows[i]["avatar"] = old
            }
            for i in floor {
                guard let id = rows[i]["id"] as? String, current[id] == nil,
                      let free = (0..<8).first(where: { !used.contains($0) }) else { continue }
                used.insert(free)
                current[id] = free
                rows[i]["avatar"] = free
            }
        }
        avatars = current
        var result = snapshot
        result["agents"] = rows
        return result
    }

    /// Dashboard requests never start a second database read.
    func read(_ reply: @escaping (Any?, String?) -> Void) {
        if reading {
            waiting.append(reply)
        } else {
            reply(snapshot, snapshot == nil ? "Local Codex activity unavailable" : nil)
        }
    }

    private func deliver() {
        let callbacks = waiting
        waiting.removeAll()
        let value = snapshot
        for reply in callbacks {
            reply(value, value == nil ? "Local Codex activity unavailable" : nil)
        }
    }
}
