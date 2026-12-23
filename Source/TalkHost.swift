import AppKit
import Combine
import SwiftUI

/// The panel belongs to the menu bar, so it survives closing the dashboard.
@MainActor
final class TalkHost: NSObject, NSWindowDelegate, ObservableObject {
    let store = TalkStore(client: CodexClient(), defaults: .standard)
    let voice = TalkVoice()
    private let shortcut = TalkShortcut()
    private let model: MenuModel
    private var window: NSWindow?
    #if TALK_UI_TEST
    var testWindow: NSWindow? { window }
    #endif
    private var subscriptions = Set<AnyCancellable>()
    @Published private(set) var hotkey = 0
    private var held = false
    private var appearance: NSAppearance?

    init(model: MenuModel, lighting: OfficeLighting) {
        self.model = model
        super.init()
        store.onReply = { [weak self] _, text in
            guard let self, self.voice.speakReplies, self.window?.isKeyWindow == true else { return }
            self.voice.read(text)
        }
        store.approve = { [weak self] chat, detail, reply in
            guard let self else { reply(false); return }
            self.ask(chat, detail, reply)
        }
        store.isBusyElsewhere = { [weak model] id in
            model?.feed.agents.contains { $0.id == id && ($0.active || $0.state == "stale") } ?? false
        }
        store.externalQuestion = { [weak model] id in
            model?.feed.agents.first { $0.id == id && $0.lead && ($0.active || $0.state == "stale") }?.questionID
        }
        // A question can arrive while a different client's conversation is already open.
        model.$feed.map { feed in
            Dictionary(uniqueKeysWithValues: feed.agents.compactMap { agent in
                agent.questionID.map { (agent.id, $0) }
            })
        }.removeDuplicates().receive(on: RunLoop.main).sink { [weak store] questions in
            guard let store, store.visible, let chat = store.selected, chat.active == nil,
                  let key = questions[chat.id], key != chat.forms.first?.item else { return }
            Task { await store.refresh(chat) }
        }.store(in: &subscriptions)
        // An idle conversation may start working in the desktop app while
        // its AgentHQ window is open. Keep the primary action in sync.
        model.$feed.map { feed in
            Set(feed.agents.filter { $0.active || $0.state == "stale" }.map(\.id))
        }.removeDuplicates().receive(on: RunLoop.main).sink { [weak store] busy in
            guard let store, store.visible, let chat = store.selected, !chat.isDraft,
                  chat.active == nil, !chat.sending, !chat.loading, chat.forms.isEmpty,
                  !chat.external, busy.contains(chat.id) else { return }
            Task { await store.refresh(chat) }
        }.store(in: &subscriptions)
        voice.state = { [weak store] in store?.state($0, $1) }
        store.$unread.combineLatest(store.$waiting, store.$asking).receive(on: RunLoop.main).sink { [weak model] unread, waiting, asking in
            model?.chatCount = unread.union(waiting).union(asking).count
        }.store(in: &subscriptions)
        store.$selected.sink { [weak self] _ in
            self?.voice.cancel()
            self?.voice.warning = nil
        }.store(in: &subscriptions)
        lighting.$state.sink { [weak self] state in
            self?.appearance = state.appearance
            self?.window?.appearance = state.appearance
        }.store(in: &subscriptions)
        shortcut.action = { [weak self] down in
            guard let self else { return }
            if down {
                guard !self.held, !self.voice.busy else { return }
                self.show(nil)
                if let chat = self.store.selected, !chat.sending, chat.forms.isEmpty {
                    self.held = true
                    self.voice.begin(chat)
                }
            } else if self.held {
                self.held = false
                self.voice.finish()
            }
        }
        setHotkey(UserDefaults.standard.integer(forKey: "TalkHotkey"))
    }

    func setHotkey(_ index: Int) {
        let ok = TalkShortcut.choices.indices.contains(index) && shortcut.set(index)
        hotkey = ok ? index : 0
        if !ok { voice.warning = "Shortcut unavailable. Choose a different shortcut." }
        UserDefaults.standard.set(hotkey, forKey: "TalkHotkey")
    }

    func choose(_ agent: MenuAgent) {
        store.open(id: agent.id, name: agent.name, title: agent.thread, lead: agent.lead ? nil : agent.projectID)
    }

    func show(_ id: String?) {
        if !store.starting {
            if let id {
                if let agent = model.feed.agents.first(where: { $0.id == id }) { choose(agent) }
                else { store.problem = "This agent is no longer visible. Reopen its chat from Agents." }
            } else if let chat = store.selected { store.select(chat) }
            else { store.compose() }
        }
        presentWindow()
    }

    func showSaved(id: String, name: String, title: String, lead: String?) -> Bool {
        guard !store.starting, !voice.busy, window?.attachedSheet == nil else { return false }
        store.open(id: id, name: name, title: title, lead: lead)
        presentWindow()
        return true
    }

    func chooseNewChat() -> Bool {
        guard !store.starting, !voice.busy, window?.attachedSheet == nil else { return false }
        store.compose()
        presentWindow()
        return true
    }

    private func presentWindow() {
        if window == nil {
            let frame = NSRect(x: 0, y: 0, width: 422, height: 565)
            let panel = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "AgentHQ · Chat"
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.contentMinSize = NSSize(width: 380, height: 430)
            panel.appearance = appearance
            panel.delegate = self
            panel.contentView = NSHostingView(rootView: TalkView(host: self, model: model, store: store, voice: voice))
            panel.center()
            if let screen = NSScreen.main {
                panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.maxX - frame.width - 22,
                                                   y: screen.visibleFrame.maxY - 28))
            }
            panel.setFrameAutosaveName("AgentHQ conversation")
            window = panel
        }
        store.visible = true
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func startProject(id: String, name: String, directory: URL, onCreated: @escaping (String) -> Void) -> Bool {
        guard !voice.busy, window?.attachedSheet == nil,
              store.startProject(id: id, name: name, directory: directory, onCreated: onCreated) else { return false }
        presentWindow()
        return true
    }

    func startChat() { _ = chooseNewChat() }

    func chooseFolder(for chat: Conversation) {
        guard store.selected === chat, chat.isDraft, !chat.sending, !voice.busy,
              let window, window.attachedSheet == nil else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.prompt = "Use folder"
        picker.message = "Choose a working folder for Codex. Your Codex permissions apply."
        picker.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, self?.store.selected === chat, !chat.sending { chat.directory = picker.url }
        }
    }

    private func ask(_ chat: Conversation, _ detail: String, _ reply: @escaping (Bool) -> Void) {
        guard let window, window.isKeyWindow, store.selected === chat, window.attachedSheet == nil,
              detail.count < 1500 else {
            chat.notice = "Declined a background approval request. Review this task in Codex."
            store.unread.insert(chat.id)
            reply(false)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "\(chat.name) requests permission"
        alert.informativeText = "\(chat.title)\n\n\(detail)"
        alert.addButton(withTitle: "Decline")
        alert.addButton(withTitle: "Allow once")
        alert.beginSheetModal(for: window) { response in reply(response == .alertSecondButtonReturn) }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        store.visible = true
        if let chat = store.selected { store.unread.remove(chat.id) }
    }

    func windowDidResignKey(_ notification: Notification) {
        store.visible = false
        held = false
        voice.cancel()
    }

    func windowWillClose(_ notification: Notification) {
        voice.cancel()
        store.visible = false
        if let chat = store.selected, chat.active == nil { store.state(chat, "idle") }
    }

    func stop() {
        voice.cancel()
        _ = shortcut.set(0)
        store.client.close()
        window?.close()
        window?.contentView = nil
        window = nil
    }
}
