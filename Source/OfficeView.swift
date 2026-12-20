import AppKit
import WebKit
import Combine

private enum OfficeScene: String {
    case office, nordic, garden, orbit
}

/// The bundled dashboard can request one projection and change appearance
/// preferences. It cannot specify paths, run SQL or send commands to Codex.
@MainActor
final class LocalOffice: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private let index: URL
    private let monitor: ActivityMonitor
    private let lighting: OfficeLighting
    private var appearanceUpdates: AnyCancellable?
    private var updates: AnyCancellable?
    private var pendingAgent: String?
    private var ready = false
    private var recovering = false
    let view: WKWebView
    var onTalk: ((String) -> Void)?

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
        lighting.refresh()
        applyLighting(lighting.state)
        let moving = !UserDefaults.standard.bool(forKey: "OfficeStill")
        let look = UserDefaults.standard.object(forKey: "ManagerLook") as? Int ?? 16
        let saved = UserDefaults.standard.string(forKey: "OfficeScene") ?? ""
        let scene = OfficeScene(rawValue: saved) ?? .office
        let js = lightingScript(lighting.state) +
            "\nwindow.officeMotion = \(moving); window.officeScene = '\(scene.rawValue)'; window.managerLook = \(look);"
        let scripts = view.configuration.userContentController
        scripts.removeAllUserScripts()
        scripts.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        view.loadFileURL(index, allowingReadAccessTo: index.deletingLastPathComponent())
    }

    func stop() {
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
        if let pendingAgent { inspect(pendingAgent) }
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
        case "animate", "still":
            UserDefaults.standard.set(command == "still", forKey: "OfficeStill")
            replyHandler(true, nil)
        default:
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

    enum Command: String { case search, new, history, scenery, refresh, about }

    func send(_ command: Command) {
        let code = "window.dispatchEvent(new CustomEvent('office-command',{detail:'\(command.rawValue)'}))"
        view.evaluateJavaScript(code, completionHandler: nil)
    }
}
