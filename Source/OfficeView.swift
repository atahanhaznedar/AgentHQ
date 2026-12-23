import AppKit
import WebKit
import Combine

private enum OfficeScene: String {
    case office, nordic, garden, orbit
}

/// The bundled dashboard can open a chat by ID or project root position.
/// It cannot submit a path, query, prompt or shell command.
@MainActor
final class LocalOffice: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let index: URL
    private let monitor: ActivityMonitor
    private let lighting: OfficeLighting
    private var appearanceUpdates: AnyCancellable?
    private var updates: AnyCancellable?
    private var pendingAgent: String?
    private var pendingSettings = false
    private var ready = false
    private var recovering = false
    let view: WKWebView
    var onTalk: ((String) -> Void)?
    var onNewChat: (() -> Bool)?
    var onStartProject: ((String, String, URL) -> Bool)?
    var onSavedChat: ((String, String, String, String?) -> Bool)?
    private let projectQueue = DispatchQueue(label: "local.agenthq.projects", qos: .userInitiated)
    private struct FloorPreferences: Codable {
        var selected: String?
        var inactive: [String]
    }
    private var preferences = UserDefaults.standard.data(forKey: "OfficeFloorPreferences")
        .flatMap { try? JSONDecoder().decode(FloorPreferences.self, from: $0) }
        ?? FloorPreferences(inactive: [])

    init(monitor: ActivityMonitor, lighting: OfficeLighting) {
        self.monitor = monitor
        self.lighting = lighting
        let resources = Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true)
        index = resources.appendingPathComponent("index.html")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = false
        view.allowsLinkPreview = false
        view.configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "office")
        appearanceUpdates = lighting.$state.sink { [weak self] value in
            self?.applyLighting(value)
        }
        updates = monitor.$snapshot.dropFirst().sink { [weak self] _ in
            guard let self, self.ready else { return }
            self.view.evaluateJavaScript("window.dispatchEvent(new Event('office-tick'))", completionHandler: nil)
        }
    }

    private func lightingScript(_ value: OfficeLighting.State) -> String {
        // The only strings interpolated here are closed enum values.
        """
        window.officeLighting = {mode: '\(value.mode.rawValue)', night: \(value.night)};
        if (document.documentElement) document.documentElement.dataset.theme = \(value.night) ? 'night' : 'day';
        """
    }

    private func applyLighting(_ value: OfficeLighting.State) {
        view.window?.appearance = value.appearance
        view.window?.backgroundColor = value.night ?
            NSColor(srgbRed: 11/255, green: 12/255, blue: 15/255, alpha: 1) : .white
        view.underPageBackgroundColor = value.night ? .black : .white
        guard ready else { return }
        let script = lightingScript(value) + "\nwindow.dispatchEvent(new Event('office-lighting'))"
        view.evaluateJavaScript(script, completionHandler: nil)
    }

    func load() {
        ready = false
        monitor.dashboardOpen = true
        monitor.refresh()
        lighting.refresh()
        applyLighting(lighting.state)
        let moving = !UserDefaults.standard.bool(forKey: "OfficeStill")
        let look = UserDefaults.standard.object(forKey: "ManagerLook") as? Int ?? 16
        let saved = UserDefaults.standard.string(forKey: "OfficeScene") ?? ""
        let scene = OfficeScene(rawValue: saved) ?? .office
        let floorJSON = (try? JSONEncoder().encode(preferences)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let js = lightingScript(lighting.state) + "\nwindow.officeFloorPrefs = \(floorJSON);" +
            "\nwindow.officeMotion = \(moving); window.officeScene = '\(scene.rawValue)'; window.managerLook = \(look);"
        let scripts = view.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        view.loadFileURL(index, allowingReadAccessTo: index.deletingLastPathComponent())
    }

    func stop() {
        ready = false
        monitor.dashboardOpen = false
        onNewChat = nil
        onStartProject = nil
        onSavedChat = nil
        updates = nil
        appearanceUpdates = nil
        view.configuration.userContentController.removeScriptMessageHandler(forName: "office", contentWorld: .page)
        view.stopLoading()
    }

    private func isDashboard(_ url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return url.standardizedFileURL.path == index.standardizedFileURL.path
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allowed = action.targetFrame?.isMainFrame == true && isDashboard(action.request.url)
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard !recovering else { return }
        recovering = true
        load()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        recovering = false
        ready = true
        // A switch can occur while WebKit is loading or recovering.
        applyLighting(lighting.state)
        if pendingSettings {
            pendingSettings = false
            pendingAgent = nil
            send(.settings)
        } else if let pendingAgent { inspect(pendingAgent) }
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.webView === view, message.frameInfo.isMainFrame,
              isDashboard(message.frameInfo.request.url), message.name == "office",
              let command = message.body as? String else {
            replyHandler(nil, "Request unavailable")
            return
        }
        switch command {
        case "snapshot":
            monitor.read(replyHandler)
        case "new-chat":
            guard onNewChat?() == true else { return replyHandler(nil, "Chat unavailable") }
            replyHandler(true, nil)
        case "animate", "still":
            UserDefaults.standard.set(command == "still", forKey: "OfficeStill")
            replyHandler(true, nil)
        default:
            if command.hasPrefix("floors:") {
                saveFloors(String(command.dropFirst(7)), replyHandler)
                return
            }
            if ["start:", "roster:", "resume:"].contains(where: command.hasPrefix) {
                handleProject(command, replyHandler)
                return
            }
            if command.hasPrefix("look:"), let look = Int(command.dropFirst(5)), (0...16).contains(look) {
                UserDefaults.standard.set(look, forKey: "ManagerLook")
                replyHandler(true, nil)
                return
            }
            if command.hasPrefix("talk:") {
                let id = String(command.dropFirst(5))
                guard UUID(uuidString: id) != nil,
                      let agents = monitor.snapshot?["agents"] as? [[String: Any]],
                      agents.contains(where: { $0["id"] as? String == id }), let onTalk else {
                    replyHandler(nil, "Session unavailable")
                    return
                }
                onTalk(id)
                replyHandler(true, nil)
                return
            }
            if let scene = OfficeScene(rawValue: command) {
                UserDefaults.standard.set(scene.rawValue, forKey: "OfficeScene")
                replyHandler(true, nil)
                return
            }
            guard let mode = LightingMode(rawValue: command) else {
                replyHandler(nil, "Request unavailable")
                return
            }
            lighting.select(mode)
            replyHandler(true, nil)
        }
    }

    private var catalog: [[String: Any]] {
        monitor.snapshot?["floors"] as? [[String: Any]] ?? []
    }

    private func enabled(_ id: String) -> Bool {
        id.isEmpty || (!preferences.inactive.contains(id) && catalog.contains { $0["id"] as? String == id })
    }

    private func saveFloors(_ json: String, _ reply: (Any?, String?) -> Void) {
        let ids = Set(catalog.compactMap { $0["id"] as? String })
        guard json.utf8.count <= 256_000,
              let value = try? JSONDecoder().decode(FloorPreferences.self, from: Data(json.utf8)),
              let selected = value.selected, selected.isEmpty || ids.contains(selected),
              !value.inactive.contains(selected), Set(value.inactive).isSubset(of: ids),
              let data = try? JSONEncoder().encode(value) else {
            return reply(nil, "Project selection unavailable")
        }
        preferences = value
        UserDefaults.standard.set(data, forKey: "OfficeFloorPreferences")
        reply(true, nil)
    }

    // Saved chats are read on demand. A second lookup on open rejects a
    // stale row if the thread moved to another project or was archived.
    private func handleProject(_ command: String, _ reply: @escaping (Any?, String?) -> Void) {
        let fields = command.components(separatedBy: ":")
        let action = fields[0], id = fields[1]
        let count = action == "roster" ? 2 : action == "start" ? 4 : 3
        guard fields.count == count, enabled(id) else {
            return reply(nil, "Floor unavailable")
        }
        if action == "start" {
            guard !id.isEmpty, let position = Int(fields[2]), position >= 0,
                  let project = catalog.first(where: { $0["id"] as? String == id }),
                  let name = project["name"] as? String,
                  let revision = project["revision"] as? String, revision == fields[3],
                  let roots = project["roots"] as? [[String: Any]],
                  roots.contains(where: { $0["index"] as? Int == position && $0["available"] as? Bool == true })
            else { return reply(nil, "Working folder unavailable") }
            projectQueue.async { [weak self] in
                let directory = try? CodexFeed().floorRoot(id: id, index: position, revision: revision)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.ready, self.enabled(id), let directory,
                          self.onStartProject?(id, name, directory) == true
                    else { return reply(nil, "Unable to start a chat in this folder") }
                    reply(true, nil)
                }
            }
            return
        }
        projectQueue.async { [weak self] in
            let rows = try? CodexFeed().floorRoster(id: id, bindings: ProjectBindings.current)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ready, self.enabled(id), let rows else {
                    return reply(nil, "Project unavailable")
                }
                if action == "roster" { return reply(rows, nil) }
                let thread = fields[2]
                guard UUID(uuidString: thread) != nil,
                      let row = rows.first(where: { $0["id"] as? String == thread }),
                      let name = row["name"] as? String, let title = row["title"] as? String,
                      let owner = row["project"] as? String, UUID(uuidString: owner) != nil,
                      self.onSavedChat?(thread, name, title, owner == thread ? nil : owner) == true
                else { return reply(nil, "Conversation unavailable") }
                reply(true, nil)
            }
        }
    }

    func talkState(_ id: String, _ state: String, _ text: String) {
        guard ready else { return }
        view.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('office-talk', {detail: {id, state, text}}))",
                                 arguments: ["id": id, "state": state, "text": CodexFeed.publicPreview(text)],
                                 in: nil, in: .page, completionHandler: nil)
    }

    func inspect(_ id: String) {
        guard ready else { pendingAgent = id; return }
        pendingAgent = nil
        view.callAsyncJavaScript("window.dispatchEvent(new CustomEvent('office-inspect', {detail: agentID}))",
                                 arguments: ["agentID": id], in: nil, in: .page, completionHandler: nil)
    }

    enum Command: String { case search, new, history, settings, refresh, about }

    func send(_ command: Command) {
        if !ready && command == .settings { pendingSettings = true; return }
        let code = "window.dispatchEvent(new CustomEvent('office-command',{detail:'\(command.rawValue)'}))"
        view.evaluateJavaScript(code, completionHandler: nil)
    }
}
