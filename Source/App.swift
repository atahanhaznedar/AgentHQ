import AppKit
import WebKit

@main
@MainActor
final class AgentHQ: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var office: LocalOffice!
    #if TALK_UI_TEST
    private let monitor = ActivityMonitor(fetch: TalkUI.snapshot)
    #else
    private let monitor = ActivityMonitor()
    #endif
    #if APP_TEST
    private let lighting = OfficeSmoke.makeLighting()
    #else
    private let lighting = OfficeLighting()
    #endif
    private var menuBar: MenuBar!
    private var talk: TalkHost!
    private var quitting = false

    static func main() {
        let app = NSApplication.shared
        let delegate = AgentHQ()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        menuBar = MenuBar(monitor: monitor, lighting: lighting) { [weak self] agent in
            self?.showDashboard(agent)
        }
        talk = TalkHost(model: menuBar.model, lighting: lighting)
        menuBar.model.showSettings = { [weak self] in self?.showSettings() }
        menuBar.model.showTalk = { [weak self] id in
            self?.menuBar.close()
            self?.talk.show(id)
        }
        talk.store.onState = { [weak self] id, state, text in
            if state == "approval" { self?.monitor.approvals.insert(id) }
            if state == "approvalResolved" || state == "offline" { self?.monitor.approvals.remove(id) }
            self?.office?.talkState(id, state, text)
        }
        talk.store.onAnswer = { [weak self] id, key in
            self?.monitor.answeredQuestions[id] = key
            self?.monitor.refresh()
        }
        talk.store.onForm = { [weak self] id, key, title in
            guard let self else { return }
            if let key, let title {
                let preview = CodexFeed.publicPreview(title)
                self.monitor.chatQuestions[id] = ["kind":"question", "key":key,
                    "text":preview.isEmpty ? "Can you check my question in Chat?" : preview]
            } else {
                self.monitor.chatQuestions.removeValue(forKey: id)
            }
            self.monitor.refresh()
        }
        monitor.start()
        #if TALK_UI_TEST
        TalkUI.run(menu: menuBar, host: talk, open: showDashboard, office: { [weak self] in self?.office })
        #endif
        #if APP_TEST
        OfficeSmoke.start(menu: menuBar, open: showDashboard, current: { [weak self] in
            (self?.office, self?.window)
        })
        #endif
    }

    private func showDashboard(_ agent: String? = nil) {
        menuBar.close()
        if window == nil {
            NSApp.setActivationPolicy(.regular)
            createDashboard()
        }
        bringForward()
        if let agent { office.inspect(agent) }
    }

    private func createDashboard() {
        let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let size = NSSize(width: min(1510, visible.width - 44), height: min(950, visible.height - 65))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "AgentHQ"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = NSSize(width: 740, height: 530)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.center()
        #if !APP_TEST
        window.setFrameAutosaveName("AgentHQ Office")
        #endif

        office = LocalOffice(monitor: monitor, lighting: lighting)
        office.onTalk = { [weak self] id in self?.menuBar.model.showTalk?(id) }
        office.onStartProject = { [weak self] id, name, directory in
            guard let self else { return false }
            self.menuBar.close()
            return self.talk.startProject(id: id, name: name, directory: directory) { [weak self] thread in
                ProjectBindings.remember(thread: thread, floor: id)
                self?.monitor.refresh()
            }
        }
        office.onSavedChat = { [weak self] id, name, title, lead in
            self?.menuBar.close()
            return self?.talk.showSaved(id: id, name: name, title: title, lead: lead) == true
        }
        office.onNewChat = { [weak self] in
            self?.menuBar.close()
            return self?.talk.chooseNewChat() == true
        }
        window.contentView = office.view
        window.makeFirstResponder(office.view)
        office.load()
    }

    private func bringForward() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window != nil { bringForward() }
        else { menuBar?.show() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        office.stop()
        office = nil
        window = nil
        // Defer the Dock change until the window finishes leaving the screen.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window == nil, !self.quitting else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        talk?.stop()
        office?.stop()
        menuBar?.stop()
        monitor.stop()
    }

    // All editing actions go through the first responder so normal macOS
    // shortcuts and input methods work in the embedded search field.
    private func installMenus() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            let submenu = NSMenu(title: name)
            item.submenu = submenu
            bar.addItem(item)
            return submenu
        }
        let app = menu("AgentHQ")
        app.addItem(withTitle: "About AgentHQ", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        #if !TALK_PREVIEW
        let check = app.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        #endif
        app.addItem(.separator())
        app.addItem(withTitle: "Hide AgentHQ", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit AgentHQ", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = menu("File")
        file.addItem(withTitle: "New Codex Chat", action: #selector(newChat), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let edit = menu("Edit")
        for (name, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
                                    ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                    ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            if key == "x" { edit.addItem(.separator()) }
            edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key)
        }

        func add(_ menu: NSMenu, _ name: String, _ key: String, _ command: LocalOffice.Command) {
            let item = menu.addItem(withTitle: name, action: #selector(performCommand(_:)), keyEquivalent: key)
            item.target = self
            item.representedObject = command.rawValue
        }
        let view = menu("View")
        view.addItem(withTitle: "Agent Chat", action: #selector(showTalk), keyEquivalent: "j").target = self
        add(view, "Search Agents or Tasks", "k", .search)
        add(view, "All Agents", "1", .new)
        add(view, "Activity Feed", "2", .history)
        view.addItem(.separator())
        add(view, "Refresh Activity", "r", .refresh)
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]

        let windows = menu("Window")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windows

        let help = menu("Help")
        add(help, "How AgentHQ Works", "?", .about)
        NSApp.mainMenu = bar
    }

    @objc private func newChat() {
        menuBar.close()
        talk.startChat()
    }

    @objc private func showTalk() { menuBar.model.showTalk?(nil) }

    @objc private func showSettings() {
        showDashboard()
        office.send(.settings)
    }

    @objc private func checkForUpdates() {
        menuBar.show()
        menuBar.releases.check()
    }

    @objc private func performCommand(_ sender: NSMenuItem) {
        guard window != nil, let name = sender.representedObject as? String,
              let command = LocalOffice.Command(rawValue: name) else { return }
        bringForward()
        if command == .refresh { monitor.refresh() }
        office.send(command)
    }
}
