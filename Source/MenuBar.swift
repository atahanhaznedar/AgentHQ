import AppKit
import Combine
import SwiftUI

/// Narrow projection of the same snapshot displayed in the dashboard.
struct MenuAgent: Identifiable {
    let id, name, role, thread, projectID, note, state, turn: String
    let lead: Bool
    let elapsed: Int?
    let steps: [Step]
    var avatar: Int

    struct Step {
        let message: String
        let date: Date
    }

    var active: Bool { state == "working" || state == "collaborating" }

    var status: String {
        switch state {
        case "working": return "Working"
        case "collaborating": return "Team"
        case "stale": return "Quiet"
        default: return turn
        }
    }

    var duration: String {
        guard let seconds = elapsed else { return "—" }
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}

struct MenuSnapshot {
    var agents: [MenuAgent] = []
    var threadCount = 0
    var date: Date?
    var offline = false
    var active: [MenuAgent] { agents.filter(\.active) }

    init(_ snapshot: [String: Any]? = nil, attempted: Bool = false) {
        guard let snapshot, let now = snapshot["now"] as? Int,
              let rows = snapshot["agents"] as? [[String: Any]],
              let projects = snapshot["projects"] as? [[String: Any]] else {
            offline = attempted
            return
        }
        date = Date(timeIntervalSince1970: Double(now) / 1000)
        var titles: [String: String] = [:]
        var notes: [String: String] = [:]
        var running = Set<String>()
        for project in projects {
            if let id = project["id"] as? String { titles[id] = project["name"] as? String }
        }
        for row in rows where row["lead"] as? Bool == true {
            if let id = row["id"] as? String { notes[id] = row["note"] as? String }
        }
        for row in rows {
            guard let id = row["id"] as? String, let project = row["project"] as? String,
                  let name = row["name"] as? String, let state = row["status"] as? String else { continue }
            let log = row["log"] as? [[String: Any]] ?? []
            let steps = log.compactMap { event -> MenuAgent.Step? in
                guard let text = event["message"] as? String, let time = event["time"] as? Int else { return nil }
                return .init(message: text.prefix(1).uppercased() + text.dropFirst(),
                             date: Date(timeIntervalSince1970: Double(time) / 1000))
            }
            let agent = MenuAgent(id: id, name: name, role: row["role"] as? String ?? "Agent",
                                  thread: titles[project] ?? "Codex thread", projectID: project, note: notes[project] ?? "",
                                  state: state, turn: row["turn"] as? String ?? "Unknown",
                                  lead: row["lead"] as? Bool == true, elapsed: row["elapsed"] as? Int,
                                  steps: steps, avatar: row["avatar"] as? Int ?? 0)
            agents.append(agent)
            if agent.active { running.insert(project) }
        }
        threadCount = running.count
    }
}

@MainActor
final class MenuModel: ObservableObject {
    @Published var feed = MenuSnapshot()
    @Published var selected: String?
    @Published var chatCount = 0
    var showTalk: ((String?) -> Void)?
    var detail: MenuAgent? {
        guard let selected else { return nil }
        return feed.agents.first { $0.id == selected }
    }
    var resize: (() -> Void)?
    var showDashboard: ((String?) -> Void)?
    var refresh: (() -> Void)?
    func select(_ id: String?) {
        selected = id
        resize?()
    }
}

@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    let model = MenuModel()
    #if APP_TEST
    let releases = OfficeSmoke.makeUpdates()
    #else
    let releases = UpdateMonitor()
    #endif
    private var releaseUpdates: AnyCancellable?
    private var chatUpdates: AnyCancellable?
    private var issueUpdates: AnyCancellable?
    private var updates: AnyCancellable?
    private let lighting: OfficeLighting
    private var appearanceUpdates: AnyCancellable?
    var isOpen: Bool { popover.isShown }
    #if APP_TEST
    var panelAppearance: NSAppearance.Name? { popover.appearance?.name }
    #endif
    var countText: String { item.button?.title.trimmingCharacters(in: .whitespaces) ?? "" }

    init(monitor: ActivityMonitor, lighting: OfficeLighting, showDashboard: @escaping (String?) -> Void) {
        self.lighting = lighting
        super.init()
        if let button = item.button {
            #if TALK_PREVIEW
            button.image = NSImage(systemSymbolName: "bubble.left.and.bubble.right.fill", accessibilityDescription: "AgentHQ Talk")
            #else
            button.image = Self.robot()
            #endif
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleNone
            button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            button.target = self
            button.action = #selector(toggle)
            button.setAccessibilityLabel("AgentHQ")
        }
        #if APP_TEST
        // Keep the test panel up while the developer switches apps to change the fixture.
        popover.behavior = .applicationDefined
        #else
        popover.behavior = .transient
        #endif
        popover.animates = false
        popover.delegate = self
        let host = NSHostingController(rootView: ActivityPanel(model: model, releases: releases))
        host.sizingOptions = []
        popover.contentViewController = host
        appearanceUpdates = lighting.$state.sink { [weak self] state in
            self?.popover.appearance = state.appearance
        }
        model.resize = { [weak self] in self?.resize() }
        model.showDashboard = { [weak self] agent in
            self?.close()
            showDashboard(agent)
        }
        model.refresh = { [weak monitor] in monitor?.refresh() }
        updates = monitor.$snapshot.sink { [weak self, weak monitor] data in
            self?.apply(MenuSnapshot(data, attempted: monitor?.attempted ?? false))
        }
        releaseUpdates = releases.$available.sink { [weak self] url in
            self?.setStatus(update: url != nil)
        }
        issueUpdates = releases.$issue.receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self, self.isOpen else { return }
            self.resize()
        }
        chatUpdates = model.$chatCount.receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self else { return }
            self.setStatus(update: self.releases.available != nil)
        }
        #if !APP_TEST && !TALK_PREVIEW
        releases.start()
        #endif
    }

    private func apply(_ value: MenuSnapshot) {
        var incoming = value
        if let selected = model.detail,
           let i = incoming.agents.firstIndex(where: { $0.id == selected.id }), !incoming.agents[i].active {
            incoming.agents[i].avatar = selected.avatar
        }
        model.feed = incoming
        if model.selected != nil && model.detail == nil { model.selected = nil }
        setStatus(update: releases.available != nil)
        if isOpen { resize() }
    }

    private func setStatus(update: Bool) {
        let value = model.feed
        let count = value.active.count
        let label = value.date != nil ? "\(count) active agent\(count == 1 ? "" : "s")" :
            value.offline ? "Codex activity unavailable" : "Checking Codex activity"
        let text = value.date != nil ? String(count) : value.offline ? "–" : "…"
        let title = text + (update ? " ↑" : "") + (model.chatCount > 0 ? " •\(model.chatCount)" : "")
        if countText != title {
            let detail = label + (update ? " · Update available" : "") +
                (model.chatCount > 0 ? " · \(model.chatCount) chats need attention" : "")
            item.button?.title = " " + title
            item.button?.toolTip = "AgentHQ · " + detail
            item.button?.setAccessibilityValue(detail)
        }
    }

    private func resize() {
        let count = model.feed.active.count
        let rows = count == 0 ? (model.feed.offline ? 172 : 136) : min(6, count) * 70 + 12
        let height = (model.detail == nil ? 162 + rows : 496) + (releases.issue == nil ? 0 : 40)
        let screen = item.button?.window?.screen ?? NSScreen.main
        let maxHeight = (screen?.visibleFrame.height ?? 700) - 30
        let size = NSSize(width: 398, height: min(CGFloat(height), maxHeight))
        if popover.contentSize != size { popover.contentSize = size }
    }

    @objc func toggle() {
        if isOpen { close() } else { show() }
    }

    func show() {
        guard let button = item.button, !isOpen else { return }
        model.refresh?()
        lighting.refresh()
        resize()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func close() { popover.performClose(nil) }

    func popoverDidClose(_ notification: Notification) {
        model.selected = nil
    }

    func stop() {
        releases.stop()
        releaseUpdates = nil
        chatUpdates = nil
        issueUpdates = nil
        updates = nil
        appearanceUpdates = nil
        close()
        NSStatusBar.system.removeStatusItem(item)
    }

    /// Transparent cutouts keep the eyes legible in light and dark menu bars.
    private static func robot() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                             xRadius: radius, yRadius: radius).fill()
            }
            rect(9.25, 12, 1.5, 4, 0.6)
            rect(8.35, 14.5, 3.3, 3.3, 1.65)
            rect(0, 4.5, 20, 5, 1.6)
            rect(2, 1, 16, 12, 4.4)
            let context = NSGraphicsContext.current?.cgContext
            context?.setBlendMode(.clear)
            rect(6.1, 5, 2.2, 4.3, 1.1)
            rect(11.7, 5, 2.2, 4.3, 1.1)
            context?.setBlendMode(.normal)
            return true
        }
        image.isTemplate = true
        return image
    }
}
