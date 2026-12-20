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
    // The manager uses the next portrait and never appears in the Codex feed.
    static let coworkerCount = 16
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

    /// Keep the same face when a turn moves between a desk, review and the lounge.
    /// Only the current snapshot's assignments live in memory. A fresh launch
    /// uses the session UUID and stable ordering, without saving a roster.
    private func assignAvatars(_ snapshot: [String: Any]) -> [String: Any] {
        guard var rows = snapshot["agents"] as? [[String: Any]] else { return snapshot }
        var current: [String: Int] = [:]
        for group in Self.portraitGroups(rows) {
            let ids = group.compactMap { rows[$0]["id"] as? String }.sorted()
            var used = Set<Int>()
            // Reserve current portraits before a new arrival can claim one.
            for id in ids {
                guard let old = avatars[id], used.insert(old).inserted else { continue }
                current[id] = old
            }
            for id in ids where current[id] == nil {
                let first = Int(UInt8(id.suffix(2), radix: 16) ?? 0)
                for offset in 0..<Self.coworkerCount {
                    let face = (first + offset) % Self.coworkerCount
                    if used.insert(face).inserted {
                        current[id] = face
                        break
                    }
                }
            }
        }
        for i in rows.indices {
            if let id = rows[i]["id"] as? String { rows[i]["avatar"] = current[id] }
        }
        avatars = current
        var result = snapshot
        result["agents"] = rows
        return result
    }

    /// Use distinct portraits throughout a small office. For larger teams,
    /// reuse faces only across floors, matching pagesFor in Web/app.js.
    private static func portraitGroups(_ rows: [[String: Any]]) -> [[Int]] {
        guard rows.count > coworkerCount else { return [Array(rows.indices)] }
        var desks = [Int](), lounge = [Int]()
        for i in rows.indices {
            switch rows[i]["status"] as? String {
            case "idle", "stale": lounge.append(i)
            default: desks.append(i)
            }
        }
        var floors = [[Int]]()
        var waiting = lounge[...]
        for start in stride(from: 0, to: desks.count, by: 7) {
            let seats = desks[start...].prefix(7)
            let sofas = waiting.prefix(min(2, 8 - seats.count))
            floors.append(Array(seats + sofas))
            waiting = waiting.dropFirst(sofas.count)
        }
        while !waiting.isEmpty {
            floors.append(Array(waiting.prefix(3)))
            waiting = waiting.dropFirst(3)
        }
        return floors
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
