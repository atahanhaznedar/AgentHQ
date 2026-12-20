import Combine
import Foundation

/// Separate from the activity monitor. Only the public release endpoint is queried.
@MainActor
final class UpdateMonitor: ObservableObject {
    typealias Lookup = () async -> ReleaseChecker.Result
    @Published private(set) var checking = false
    @Published private(set) var notice = "Check for updates"
    @Published private(set) var available: URL?
    @Published private(set) var automatic: Bool
    private let defaults: UserDefaults
    private let lookup: Lookup
    private var timer: Timer?
    private var task: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, lookup: @escaping Lookup = { await ReleaseChecker().check() }) {
        self.defaults = defaults
        self.lookup = lookup
        automatic = !defaults.bool(forKey: "DisableAutomaticUpdateChecks")
    }

    func setAutomatic(_ enabled: Bool) {
        automatic = enabled
        defaults.set(!enabled, forKey: "DisableAutomaticUpdateChecks")
        if enabled { start() } else { timer?.invalidate(); timer = nil }
    }

    func start() {
        guard automatic, timer == nil else { return }
        let daily = Timer(timeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.automatic else { return }
                self.check()
            }
        }
        timer = daily
        RunLoop.main.add(daily, forMode: .common)
        check()
    }

    func check() {
        guard !checking else { return }
        checking = true
        task = Task { [weak self, lookup] in
            let result = await lookup()
            guard let self, !Task.isCancelled else { return }
            self.checking = false
            self.task = nil
            // A temporary connection failure must not erase a known update.
            switch result {
            case .available(let version, let url):
                self.notice = "Get v\(version)"
                self.available = url
            case .current:
                self.notice = "Up to date"
                self.available = nil
            case .noRelease:
                self.notice = "No public release"
                self.available = nil
            case .rateLimited, .offline, .unavailable:
                guard self.available == nil else { return }
                switch result {
                case .rateLimited: self.notice = "Try again later"
                case .offline: self.notice = "Offline · Retry"
                default: self.notice = "Check failed · Retry"
                }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        task?.cancel()
        task = nil
        checking = false
    }
}
