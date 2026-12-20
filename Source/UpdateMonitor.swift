import Combine
import Foundation

/// Release discovery never downloads or starts an installation.
@MainActor
final class UpdateMonitor: ObservableObject {
    typealias Lookup = () async -> ReleaseChecker.Result
    @Published private(set) var checking = false
    @Published private(set) var installing = false
    @Published private(set) var issue: String?
    @Published private(set) var notice = "Check for updates"
    @Published private(set) var available: URL?
    @Published private(set) var automatic: Bool
    private let defaults: UserDefaults
    private let lookup: Lookup
    private var offeredVersion: String?
    private let installer = UpdateInstaller()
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
        guard !checking, !installing else { return }
        checking = true
        task = Task { [weak self, lookup] in
            let result = await lookup()
            guard let self, !Task.isCancelled else { return }
            self.checking = false
            self.task = nil
            // A temporary connection failure must not erase a known update.
            switch result {
            case .available(let version, let url):
                self.issue = nil
                self.offeredVersion = version
                self.notice = "Update & Restart · \(version)"
                self.available = url
            case .current, .noRelease:
                self.issue = nil
                self.offeredVersion = nil
                self.notice = result == .current ? "Up to date" : "No public release"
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

    func install() {
        guard !checking, !installing, let version = offeredVersion else { return }
        issue = nil
        installing = true
        notice = "Verifying update…"
        installer.begin(version: version, progress: { [weak self] message in
            self?.notice = message
        }, failed: { [weak self] message in
            self?.issue = message
            self?.notice = "Retry & Restart · \(version)"
            self?.installing = false
        })
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        task?.cancel()
        task = nil
        checking = false
    }
}
