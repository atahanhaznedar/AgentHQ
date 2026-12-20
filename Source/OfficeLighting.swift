import AppKit
import Combine

enum LightingMode: String, CaseIterable {
    case auto, day, night

    private static let daylight = 7..<19

    func isNight(at date: Date, calendar: Calendar) -> Bool {
        switch self {
        case .day: return false
        case .night: return true
        case .auto: return !Self.daylight.contains(calendar.component(.hour, from: date))
        }
    }

    func nextSwitch(after date: Date, calendar: Calendar) -> Date? {
        guard self == .auto else { return nil }
        // Match a local wall-clock hour across midnight and daylight saving.
        let hour = isNight(at: date, calendar: calendar) ? Self.daylight.lowerBound : Self.daylight.upperBound
        return calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: 0, second: 0),
                                 matchingPolicy: .nextTime)
    }
}

/// One local clock for the menu, title bar and office, independent of the Codex feed.
@MainActor
final class OfficeLighting {
    struct State: Equatable {
        let mode: LightingMode
        let night: Bool

        var appearance: NSAppearance? { NSAppearance(named: night ? .darkAqua : .aqua) }
    }

    @Published private(set) var state: State
    private var timer: Timer?
    private var observers = Set<AnyCancellable>()
    private let defaults: UserDefaults
    private let now: () -> Date

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        let mode = LightingMode(rawValue: defaults.string(forKey: "OfficeTheme") ?? "") ?? .auto
        state = State(mode: mode, night: mode.isNight(at: now(), calendar: .autoupdatingCurrent))
        let system = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        for event in [system.publisher(for: .NSSystemTimeZoneDidChange),
                      system.publisher(for: .NSSystemClockDidChange),
                      workspace.publisher(for: NSWorkspace.didWakeNotification)] {
            event.receive(on: RunLoop.main).sink { [weak self] _ in
                self?.refresh()
            }.store(in: &observers)
        }
        refresh()
    }

    func select(_ mode: LightingMode) {
        defaults.set(mode.rawValue, forKey: "OfficeTheme")
        update(mode)
    }

    func refresh() { update(state.mode) }

    private func update(_ mode: LightingMode) {
        timer?.invalidate()
        timer = nil
        let date = now()
        let calendar = Calendar.autoupdatingCurrent
        let value = State(mode: mode, night: mode.isNight(at: date, calendar: calendar))
        if state != value { state = value }
        guard let next = mode.nextSwitch(after: date, calendar: calendar) else { return }
        let fireDate = Date().addingTimeInterval(next.timeIntervalSince(date))
        let alarm = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer = alarm
        RunLoop.main.add(alarm, forMode: .common)
    }

    deinit { timer?.invalidate() }
}
