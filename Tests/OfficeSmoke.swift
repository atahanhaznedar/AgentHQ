// Included only in builds made with --smoke-test. Reports no thread contents.
import AppKit
import WebKit

@MainActor
enum OfficeSmoke {
    struct Failure: Error { let message: String }

    // Advance only this test app's lighting clock. Leave macOS and Codex time intact.
    private static var offset: TimeInterval = 0

    static func makeUpdates() -> UpdateMonitor {
        var responses: [ReleaseChecker.Result] = [
            .available(version: "2.0", url: ReleaseChecker.releasesURL.appendingPathComponent("tag/v2.0")),
            .offline, .current
        ]
        return UpdateMonitor { responses.isEmpty ? .current : responses.removeFirst() }
    }

    static func makeLighting() -> OfficeLighting {
        let env = ProcessInfo.processInfo.environment
        if env["TEST_THEME"] == "1" || env["TEST_PREVIEW"] != nil {
            UserDefaults.standard.removeObject(forKey: "OfficeTheme")
            jump(to: 22)
        }
        return OfficeLighting(now: { Date().addingTimeInterval(offset) })
    }

    private static func jump(to hour: Int, secondsBefore: Double = 0) {
        let now = Date()
        let target = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now)!
        offset = target.timeIntervalSince(now) - secondsBefore
    }

    static func start(menu: MenuBar, open: @escaping (String?) -> Void,
                      current: @escaping () -> (LocalOffice?, NSWindow?)) {
        Task { @MainActor in
            let env = ProcessInfo.processInfo.environment
            // App Nap can coalesce the short timers used by the simulated clock.
            let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                                 reason: "AgentHQ interface tests")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            if env["TEST_MOTION"] == "1" {
                UserDefaults.standard.removeObject(forKey: "OfficeStill")
            }
            let offline = env["TEST_OFFLINE"] == "1"
            let testingFloors = env["TEST_FLOORS"] == "1"
            let savedPreferences = UserDefaults.standard.data(forKey: "OfficeFloorPreferences")
            if testingFloors {
                guard Bundle.main.bundleIdentifier == "local.agenthq.smoketest",
                      let home = env["CODEX_HOME"],
                      FileManager.default.fileExists(atPath: home + "/.agenthq-menu-fixture")
                else { print("FAIL. Project tests require an isolated fixture"); exit(1) }
                UserDefaults.standard.removeObject(forKey: "OfficeFloorPreferences")
            }
            func pause(_ ms: UInt64) async throws {
                try await Task.sleep(nanoseconds: ms * 1_000_000)
            }
            guard current().1 == nil else { print("FAIL. Dashboard shown at launch"); exit(1) }
            for _ in 0..<90 where menu.countText == "…" { try await pause(125) }
            guard menu.countText == (offline ? "–" : String(menu.model.feed.active.count)) else {
                print("FAIL. Menu count and feed differ"); exit(1)
            }
            if let expected = env["EXPECT_ACTIVE"], menu.countText != expected {
                print("FAIL. Unexpected count"); exit(1)
            }
            menu.show()
            try await pause(400)
            guard menu.isOpen, current().1 == nil else { print("FAIL. Menu-only launch"); exit(1) }
            print("Verified menu bar launch without a dashboard. Count:", menu.countText)
            fflush(stdout)
            if env["TEST_MANUAL"] == "1" { return }
            if env["TEST_UPDATES"] == "1" {
                let count = menu.countText
                menu.releases.setAutomatic(true)
                try await pause(250)
                precondition(menu.countText == count + " ↑" && menu.releases.notice == "Update & Restart · 2.0")
                menu.releases.setAutomatic(false)
                precondition(!UpdateMonitor().automatic)
                menu.releases.check()
                try await pause(250)
                precondition(menu.releases.available != nil && menu.countText == count + " ↑")
                menu.releases.setAutomatic(true)
                try await pause(250)
                precondition(menu.releases.notice == "Up to date" && menu.countText == count)
                precondition(menu.isOpen && current().1 == nil)
                print("Verified menu update indicator, offline fallback, opt-out and manual checks.")
            }
            let selected = menu.model.feed.active.first?.id
            if let selected {
                menu.model.select(selected)
                try await pause(150)
                guard menu.model.detail?.id == selected, current().1 == nil else { exit(1) }
            }
            let testingScenes = !offline && (testingFloors || env["TEST_THEME"] == "1" || env["TEST_PREVIEW"] != nil)
            let savedScene = UserDefaults.standard.string(forKey: "OfficeScene")
            if testingScenes { UserDefaults.standard.removeObject(forKey: "OfficeScene") }
            func restoreScene() {
                if testingScenes { UserDefaults.standard.set(savedScene, forKey: "OfficeScene") }
                if testingFloors { UserDefaults.standard.set(savedPreferences, forKey: "OfficeFloorPreferences") }
            }
            menu.model.showDashboard?(selected)
            guard let office = current().0, let window = current().1 else { restoreScene(); exit(1) }
            // WebKit suspends CSS transitions and frame callbacks when another
            // window completely covers the fixture. Only opt in for UI runs.
            if env["TEST_KEEP_VISIBLE"] == "1", let home = env["CODEX_HOME"],
               FileManager.default.fileExists(atPath: home + "/.agenthq-menu-fixture") {
                // A floating window on an inactive Space is still occluded.
                window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                window.level = .floating
                window.orderFrontRegardless()
                // Allow the menu-to-window transition to finish before checking motion.
                for _ in 0..<40 {
                    if window.occlusionState.contains(.visible) { break }
                    try await pause(150)
                }
            }
            func check(_ expression: String, _ description: String) async throws {
                let value = try await office.view.evaluateJavaScript(expression)
                guard value as? Bool == true else { throw Failure(message: description) }
                print("Verified", description)
            }
            @MainActor func checkCommand(_ command: LocalOffice.Command, _ condition: String, _ description: String) async throws {
                office.send(command)
                for _ in 0..<25 {
                    if try await office.view.evaluateJavaScript(condition) as? Bool == true {
                        print("Verified", description)
                        return
                    }
                    try await pause(80)
                }
                throw Failure(message: description)
            }
            func click(_ id: String) async throws {
                _ = try await office.view.evaluateJavaScript("document.getElementById('\(id)').click(); true")
            }
            func sceneState(_ scene: String) -> String {
                """
                (() => {
                    const loaded = (selector, file) => {
                        const image = document.querySelector(selector);
                        return image.complete && image.naturalWidth > 0 && image.src.endsWith('assets/' + file);
                    };
                    const titles = {office: 'Codex Office', nordic: 'Nordic Office', orbit: 'Orbit Station', garden: 'Kyoto Garden'};
                    return !document.querySelector('#modal').open &&
                        document.documentElement.dataset.scene === '\(scene)' &&
                        document.querySelector('.floor').getAttribute('aria-label') === titles['\(scene)'] &&
                        loaded('.room.day-room', '\(scene).webp') && loaded('.room.night-room', '\(scene)-night.webp');
                })()
                """
            }
            func openScenes() async throws {
                try await click("settings")
                _ = try await office.view.callAsyncJavaScript("""
                    await Promise.all([...document.querySelectorAll('#modal .scene-choice img')].map(img => img.decode()));
                    return true;
                    """, contentWorld: .page)
                try await pause(400)
                try await check("""
                (() => {
                    const buttons = [...document.querySelectorAll('#modal[open] button.scene-choice')];
                    const scene = document.documentElement.dataset.scene;
                    return buttons.map(b => b.dataset.scene).sort().join() === 'garden,nordic,office,orbit' &&
                        buttons.every(b => b.getAttribute('aria-pressed') === String(b.dataset.scene === scene));
                })()
                """, "scene chooser and active option")
            }
            func selectScene(_ scene: String) async throws {
                // Compare IDs inside WebKit. Never pass an agent identifier to the test log.
                let signature = """
                JSON.stringify([[...document.querySelectorAll('.agent')].map(b => b.dataset.id).sort(),
                    document.querySelector('#lighting').value, document.documentElement.dataset.theme,
                    document.querySelector('#live').dataset.mode])
                """
                _ = try await office.view.evaluateJavaScript("""
                    window.beforeScene = \(signature);
                    document.querySelector('#modal[open] .scene-choice[data-scene="\(scene)"]').click(); true
                    """)
                try await pause(600)
                guard UserDefaults.standard.string(forKey: "OfficeScene") == scene else {
                    throw Failure(message: "\(scene) scene preference")
                }
                try await check("""
                    \(sceneState(scene)) && window.beforeScene === \(signature)
                    """, "\(scene) artwork and title, closed chooser, unchanged agents, feed and lighting")
            }
            func chooseLighting(_ mode: String) async throws {
                _ = try await office.view.evaluateJavaScript("""
                (() => {
                    const select = document.getElementById('lighting');
                    select.value = '\(mode)';
                    return select.dispatchEvent(new Event('change'));
                })()
                """)
                try await pause(600)
                guard UserDefaults.standard.string(forKey: "OfficeTheme") == mode else {
                    throw Failure(message: "\(mode) preference")
                }
            }
            @MainActor func verifyLighting(_ scene: String, _ mode: String) async throws {
                let expected: NSAppearance.Name = scene == "night" ? .darkAqua : .aqua
                guard window.appearance?.name == expected, menu.panelAppearance == expected else {
                    throw Failure(message: "Native appearance for \(mode) \(scene)")
                }
                let ready = """
                    document.documentElement.dataset.theme === '\(scene)' &&
                    document.getElementById('lighting').value === '\(mode)' &&
                    getComputedStyle(document.querySelector('.room.\(scene)-room')).opacity === '1' &&
                    getComputedStyle(document.querySelector('.room.\(scene == "day" ? "night" : "day")-room')).opacity === '0'
                    """
                // WebKit can start the fade a few frames after the native window changes.
                for _ in 0..<20 {
                    if try await office.view.evaluateJavaScript(ready) as? Bool == true { break }
                    try await pause(75)
                }
                if try await office.view.evaluateJavaScript(ready) as? Bool != true {
                    let state = try await office.view.evaluateJavaScript("""
                      [document.visibilityState, document.documentElement.dataset.theme,
                       document.getElementById('lighting').value,
                       ...Array.from(document.querySelectorAll('.room'), r => getComputedStyle(r).opacity)].join(' ')
                    """)
                    throw Failure(message: "\(mode) · \(scene) lighting. WebKit state \(state as? String ?? "unknown")")
                }
                print("Verified \(mode) · \(scene) across office, window and panel")
            }
            func waitFor(_ mode: String) async throws {
                for _ in 0..<90 {
                    let result = try? await office.view.evaluateJavaScript("document.querySelector('#live')?.dataset.mode === '\(mode)'")
                    if result as? Bool == true { return }
                    try await pause(125)
                }
                let actual = try? await office.view.evaluateJavaScript("document.querySelector('#live')?.innerText || 'not loaded'")
                throw Failure(message: "Expected \(mode), got \(actual as? String ?? "unknown")")
            }
            do {
                let visitID = env["TEST_VISITS"] == "1" ? menu.model.feed.active.last?.id : nil
                let loungeID = menu.model.feed.agents.first { $0.state == "idle" }?.id
                if env["TEST_VISITS"] == "1" {
                    guard !offline, Bundle.main.bundleIdentifier == "local.agenthq.smoketest",
                          let home = env["CODEX_HOME"],
                          FileManager.default.fileExists(atPath: home + "/.agenthq-menu-fixture"),
                          menu.model.feed.active.count == 2, visitID != nil, loungeID != nil else {
                        throw Failure(message: "TEST_VISITS requires the small menu fixture and --smoke-test")
                    }
                }
                if offline {
                    try await waitFor("Offline")
                    try await check("!document.getElementById('offline').hidden", "offline message")
                } else {
                    try await waitFor("Live")
                    try await pause(300)
                    if testingScenes { try await check(sceneState("office"), "default office scene") }
                    if selected != nil {
                        try await check("document.querySelector('#drawer').open", "menu to inspector navigation")
                        try await check("document.querySelector('#drawer').close(); true", "return to dashboard")
                    }
                    if let path = env["TEST_PREVIEW"], let home = env["CODEX_HOME"],
                       FileManager.default.fileExists(atPath: home + "/.agenthq-menu-fixture") {
                        // Only the isolated menu_fixture.py records can be used to make a preview.
                        window.setContentSize(NSSize(width: 1420, height: 880))
                        try await pause(450)
                        @MainActor func save(_ name: String) async throws {
                            let config = WKSnapshotConfiguration()
                            config.snapshotWidth = NSNumber(value: 1420 / Double(window.backingScaleFactor))
                            let image = try await office.view.takeSnapshot(configuration: config)
                            guard let tiff = image.tiffRepresentation,
                                  let bits = NSBitmapImageRep(data: tiff),
                                  let png = bits.representation(using: .png, properties: [:]) else {
                                throw Failure(message: "Preview unavailable")
                            }
                            try png.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
                        }
                        try await save("night")
                        try await click("paths")
                        try await pause(2000)
                        try await save("walk")
                        try await click("paths")
                        try await chooseLighting("day")
                        try await save("day")
                        try await click("appearance")
                        try await pause(400)
                        try await save("characters")
                        try await check("document.querySelector('#modal').close(); true", "return to floor")
                        try await click("cafe")
                        try await pause(400)
                        try await save("menu")
                        try await check("document.querySelector('[data-serve=coffee]').click(); true", "manager coffee order")
                        for _ in 0..<150 {
                            if try await office.view.evaluateJavaScript("document.querySelector('#cafe').dataset.phase") as? String == "brew" { break }
                            try await pause(80)
                        }
                        try await check("document.querySelector('#boss').dataset.pose === 'reach' && document.querySelector('#cafe').dataset.phase === 'brew'", "manager reached the machine")
                        try await pause(550)
                        try await save("barista")
                        try await click("cancel-walk")
                        for scene in ["orbit", "nordic", "garden"] {
                            try await openScenes()
                            if scene == "orbit" { try await save("chooser") }
                            try await selectScene(scene)
                            try await save(scene + "-day")
                            try await chooseLighting("night")
                            try await save(scene + "-night")
                            try await chooseLighting("day")
                        }
                        try await openScenes()
                        try await selectScene("office")
                        try await chooseLighting("auto")
                    }
                    if env["TEST_MOTION"] == "1" { try await MotionSmoke.run(office: office) }
                    if testingFloors {
                        try await check("!document.querySelector('#scenery, .room-swatch')", "no main office picker")
                        try await checkCommand(.settings, "document.querySelector('#modal').open && document.querySelector('#office-design')?.textContent === 'Office design'", "office settings command")
                        try await selectScene("nordic")
                        try await openScenes()
                        try await selectScene("office")
                        try await verifyProjectFloors(office: office)
                    }
                    if let visitID, let loungeID {
                        try await verifyVisits(office: office, agentID: visitID, loungeID: loungeID)
                    }
                    if env["TEST_THEME"] == "1" {
                        try await verifyLighting("night", "auto")
                        try await chooseLighting("day")
                        try await verifyLighting("day", "day")
                        try await chooseLighting("night")
                        jump(to: 12)
                        NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
                        try await pause(150)
                        try await verifyLighting("night", "night")
                        try await chooseLighting("auto")
                        try await verifyLighting("day", "auto")

                        // Both transitions must fire on their own with the feed paused.
                        try await click("live")
                        try await waitFor("Paused")
                        for scene in ["orbit", "office", "nordic", "garden"] {
                            try await openScenes()
                            try await selectScene(scene)
                            try await verifyLighting("day", "auto")
                        }
                        for (hour, target) in [(19, "night"), (7, "day")] {
                            jump(to: hour, secondsBefore: 1.2)
                            NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
                            try await pause(250)
                            try await verifyLighting(target == "night" ? "day" : "night", "auto")
                            // Wait for the native alarm, then allow the 450 ms WebKit fade to finish.
                            let expected: NSAppearance.Name = target == "night" ? .darkAqua : .aqua
                            for _ in 0..<45 {
                                if window.appearance?.name == expected && menu.panelAppearance == expected { break }
                                try await pause(100)
                            }
                            try await pause(600)
                            try await verifyLighting(target, "auto")
                        }
                        try await waitFor("Paused")
                        jump(to: 23)
                        NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
                        try await pause(700)
                        try await verifyLighting("night", "auto")
                        try await click("live")
                        try await waitFor("Live")
                        for width in [740, 1001, 1030, 1150, 1220, 1366] {
                            window.setContentSize(NSSize(width: width, height: 790))
                            try await pause(160)
                            try await check("""
                            (() => {
                                const rect = selector => document.querySelector(selector).getBoundingClientRect();
                                const row = rect('.toolrow');
                                const apart = (a, b) => a.right <= b.left + 1 || b.right <= a.left + 1 ||
                                    a.bottom <= b.top + 1 || b.bottom <= a.top + 1;
                                const controls = [...document.querySelectorAll('.office-title > *, .tools > *')]
                                    .map(item => item.getBoundingClientRect()).filter(r => r.width && r.height);
                                return apart(rect('.office-title'), rect('.tools')) &&
                                    controls.every((r, i) => r.left >= row.left - 1 && r.right <= row.right + 1 &&
                                        controls.slice(0, i).every(other => apart(r, other)));
                            })()
                            """, "toolbar bounds and non-overlapping controls at \(width)")
                        }
                    }
                    try await check("Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)", "bundled images")
                    try await check("Array.from(document.fonts).some(f => f.status === 'loaded')", "local font")
                    try await check("document.documentElement.scrollWidth <= innerWidth + 1", "initial window layout")
                    try await check("document.querySelectorAll('.stat b').length === 4 && Number.isFinite(Number(document.querySelector('.stat b').textContent))", "live counters")
                    try await check("window.initialStamp = document.querySelector('#sync').innerText; !!window.initialStamp", "first sync")
                    try await pause(2600)
                    try await check("window.initialStamp !== document.querySelector('#sync').innerText", "automatic refresh")
                    try await click("live")
                    try await waitFor("Paused")
                    try await checkCommand(.new, "document.querySelector('#modal').open && document.querySelectorAll('.roster').length === Number(document.querySelector('.stat b').textContent)", "all agents menu")
                    if try await office.view.evaluateJavaScript("!!document.querySelector('.roster')") as? Bool == true {
                        try await check("document.querySelector('.roster').click(); document.querySelector('#drawer').open && !!document.querySelector('#elapsed')", "agent inspector")
                    }
                    try await checkCommand(.history, "!!document.querySelector('#modal[open] #all-events')", "activity menu")
                    try await checkCommand(.search, "document.activeElement?.id === 'search'", "search shortcut")
                    try await click("live")
                    try await waitFor("Live")
                    window.setContentSize(NSSize(width: 780, height: 610))
                    try await pause(400)
                    try await check("innerWidth < 800 && document.documentElement.scrollWidth <= innerWidth + 1", "narrow window layout")
                }
                let oldTime = menu.model.feed.date
                window.performClose(nil)
                try await pause(2500)
                guard current().0 == nil, current().1 == nil, NSApp.activationPolicy() == .accessory,
                      offline || oldTime != menu.model.feed.date else {
                    throw Failure(message: "Background monitor after window close")
                }
                menu.show()
                try await pause(200)
                guard menu.isOpen else { throw Failure(message: "Return to menu") }
                if env["TEST_THEME"] == "1" {
                    jump(to: 9)
                    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification,
                                                                object: NSWorkspace.shared)
                    try await pause(500)
                    guard menu.panelAppearance == .aqua, current().1 == nil else {
                        throw Failure(message: "Menu-only lighting on wake")
                    }
                    print("Verified morning lighting on simulated wake without opening the dashboard.")
                }
                open(nil)
                try await pause(900)
                guard let reopened = current().0, current().1?.isVisible == true, reopened !== office,
                      try await reopened.view.evaluateJavaScript("document.getElementById('live').dataset.mode") as? String == (offline ? "Offline" : "Live")
                else { throw Failure(message: "Dashboard reopen") }
                if testingFloors {
                    let restored = try await reopened.view.evaluateJavaScript("""
                        document.querySelector('#floor-name').textContent === 'Fieldwork Studio' &&
                        !document.querySelector('#floor-list [data-floor="archive"]')
                        """)
                    guard restored as? Bool == true else { throw Failure(message: "Saved floor preferences") }
                    print("Verified project selection and inactive floors after reopen.")
                }
                if env["TEST_THEME"] == "1" {
                    guard try await reopened.view.evaluateJavaScript("document.documentElement.dataset.theme === 'day' && document.getElementById('lighting').value === 'auto'") as? Bool == true else {
                        throw Failure(message: "Automatic lighting after reopen")
                    }
                    if !offline {
                        guard try await reopened.view.evaluateJavaScript(sceneState("garden")) as? Bool == true else {
                            throw Failure(message: "Saved garden scene after reopen")
                        }
                        print("Verified saved garden scene in automatic daylight after reopen.")
                    }
                }
                restoreScene()
                print("PASS. Monitoring survived window close and reopen.")
                fflush(stdout)
                NSApp.terminate(nil)
            } catch {
                restoreScene()
                if let failure = error as? Failure {
                    print("FAIL", failure.message)
                } else {
                    let e = error as NSError
                    print("FAIL", e.domain, e.code, e.userInfo["WKJavaScriptExceptionLineNumber"] ?? "-")
                }
                fflush(stdout)
                exit(1)
            }
        }
    }

    // Exercise the WKWebView bridge and the actual project indexes, intercepting
    // every handoff before the native chat client can create or read a thread.
    private static func verifyProjectFloors(office: LocalOffice) async throws {
        var starts = [(String, URL)](), saved = [String](), picks = 0
        let project = office.onStartProject, chat = office.onSavedChat, newChat = office.onNewChat
        defer { office.onStartProject = project; office.onSavedChat = chat; office.onNewChat = newChat }
        office.onStartProject = { id, _, folder in starts.append((id, folder)); return true }
        office.onSavedChat = { _, _, title, _ in saved.append(title); return true }
        office.onNewChat = { picks += 1; return true }
        let result = try await office.view.callAsyncJavaScript(#"""
        const one = selector => document.querySelector(selector);
        const click = selector => one(selector).click();
        const post = message => window.webkit.messageHandlers.office.postMessage(message);
        async function waitFor(test) {
            for(let i=0; i<100 && !test(); i++) await new Promise(resolve => setTimeout(resolve, 40));
            if (!test()) throw Error('project control timed out');
        }
        const select = id => click('#floor-list [data-floor="' + id + '"]');
        select('');
        if (document.querySelectorAll('.agent').length !== 1) return 'Others';
        click('#start-work');
        await waitFor(() => !one('#start-work').disabled);
        select('archive');
        if (one('.agent')) return 'nonempty archive';
        click('#start-work');
        await waitFor(() => !one('#start-work').disabled);
        select('studio');
        if (document.querySelectorAll('.agent').length !== 2) return 'wrong studio occupants';
        click('#start-work');
        click('[data-root-index="1"]');
        await waitFor(() => !one('#start-work').disabled);
        click('#floor-roster');
        await waitFor(() => one('#saved-agents [data-resume]'));
        const search = one('#floor-search');
        search.value = 'Prior session';
        search.dispatchEvent(new Event('input'));
        const prior = one('#saved-agents [data-resume]');
        if (!prior || document.querySelectorAll('[data-resume]').length !== 1) return 'saved agent search';
        prior.click();
        await waitFor(() => !one('#modal').open);
        click('#manage-floors');
        click('[data-project-id="archive"]');
        click('#save-floors');
        await waitFor(() => !one('#modal').open);
        const catalog = (await post('snapshot')).floors;
        const rev = id => catalog.find(f => f.id === id).revision;
        const invalid = ['start:studio:42:' + rev('studio'), 'start:studio:/tmp:' + rev('studio'),
                         'start:archive:0:' + rev('archive'), 'start:studio:1:stale', 'start:studio:1',
                         'resume::' + prior.dataset.resume, 'roster:archive',
                         'floors:{"inactive":[],"selected":"bogus"}'];
        for (const command of invalid) {
            try { await post(command); return 'accepted invalid bridge message'; } catch {}
        }
        return 'pass';
        """#, arguments: [:], contentWorld: .page)
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"]!)
        guard result as? String == "pass", picks == 1, saved == ["Prior session"],
              starts.map({ $0.0 }) == ["archive", "studio"],
              starts.map({ $0.1.resolvingSymlinksInPath().path }) == [home,home.deletingLastPathComponent()].map({ $0.resolvingSymlinksInPath().path })
        else { throw Failure(message: "Project floor handoffs: \(result as? String ?? "failed")") }
        print("Verified project floors, older chats, folder selection and invalid command rejection.")
    }

    // Exercise the real WebKit message handler, intercepting the handoff before any chat opens.
    private static func verifyVisits(office: LocalOffice, agentID: String, loungeID: String) async throws {
        let defaults = UserDefaults.standard
        let still = defaults.object(forKey: "OfficeStill")
        let look = defaults.object(forKey: "ManagerLook")
        let previous = office.onTalk
        var chats = [String]()
        office.onTalk = { chats.append($0) }
        defer {
            office.onTalk = previous
            defaults.set(still, forKey: "OfficeStill")
            defaults.set(look, forKey: "ManagerLook")
        }

        let helpers = #"""
        const one = selector => document.querySelector(selector);
        const pressed = button => button.getAttribute('aria-pressed') === 'true';
        const boss = one('#boss'), cancel = one('#cancel-walk'), motion = one('#motion');
        const target = one('.agent[data-id="' + agentID + '"]'), modal = one('#modal');
        const key = (node, key, type = 'keydown', repeat = false) => node.dispatchEvent(
          new KeyboardEvent(type, {key, code:key, repeat, bubbles:true, cancelable:true}));
        async function until(predicate, timeout = 6000) {
          const end = performance.now() + timeout;
          do {
            if (predicate()) return true;
            await new Promise(resolve => setTimeout(resolve, 60));
          } while (performance.now() < end);
          return false;
        }
        """#
        func run(_ script: String) async throws {
            let result = try await office.view.callAsyncJavaScript(
                helpers + "\n" + script + "\nreturn 'pass';",
                arguments: ["agentID": agentID, "loungeID": loungeID], contentWorld: .page)
            guard result as? String == "pass" else {
                throw Failure(message: result as? String ?? "Missing visit test result")
            }
        }
        // A WebKit evaluation can return before its last postMessage reaches Swift.
        func waitForBridge(_ message: String, until ready: () -> Bool) async throws {
            for _ in 0..<20 {
                if ready() { return }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            if !ready() { throw Failure(message: message) }
        }

        let moving = try await office.view.evaluateJavaScript(
            "document.querySelector('#motion').getAttribute('aria-pressed') === 'true'") as? Bool == true
        try await run(#"""
        if (!await until(() => !document.hidden && !one('dialog[open]')))
          return document.hidden ? 'test window is occluded' : 'unexpected dialog remained open';
        if (!target || !one('#boss #boss-status')?.textContent.trim()) return 'manager or colleague missing';
        const pan = one('.pan'), nearby = one('button#nearby-chat'), search = one('#search');
        if (!nearby) return 'missing nearby chat button';
        const tap = (node, name) => {
          const unhandled = key(node, name);
          key(node, name, 'keyup');
          return unhandled;
        };
        const x = () => parseFloat(boss.style.left) * .2;
        const y = () => parseFloat(boss.style.top) * .128;
        const P = window.OfficePaths, moving = pressed(motion);
        pan.focus({preventScroll:true});
        if (!cancel.hidden) cancel.click();
        if (moving && x() < 12) {
          const start = x();
          key(pan, 'ArrowRight');
          const walked = await until(() => x() > start + .4);
          key(pan, 'ArrowRight', 'keyup');
          if (!walked) return 'holding an arrow did not move the manager';
          const stop = x();
          await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
          if (x() !== stop || boss.matches('.walking')) return 'manager kept moving after keyup';
        }
        // Fixed steps remove timer dependence. A combined preview run starts at the counter.
        if (moving) motion.click();
        for (let i=0; i<5 && y()>P.aisle+.01; i++) tap(document, 'ArrowUp');
        for (let i=0; i<40; i++) tap(document, 'ArrowRight');
        if (Math.abs(x()-P.counter[0]) > .01 || Math.abs(y()-P.aisle) > .01 || !nearby.hidden)
          return 'right arrow did not stop at the end of the aisle';
        for (let i=0; i<20 && nearby.hidden; i++) tap(document, 'ArrowLeft');
        if (nearby.hidden || nearby.disabled || nearby.dataset.id !== loungeID)
          return 'approaching the lounge did not identify its occupant';
        const position = boss.style.left;
        search.focus({preventScroll:true});
        if (!tap(search, 'ArrowRight') || !tap(search, 'Enter') || document.activeElement !== search ||
            boss.style.left !== position) return 'office controls intercepted search keys';
        pan.focus({preventScroll:true});
        """#)
        guard chats.isEmpty else { throw Failure(message: "Approaching or searching opened chat") }
        try await run(#"""
        const pan = one('.pan');
        key(pan, 'Enter');
        key(pan, 'Enter', 'keydown', true);
        key(pan, 'Enter', 'keyup');
        """#)
        try await waitForBridge("Expected one native chat for the nearby lounge occupant") { chats == [loungeID] }
        chats.removeFirst() // Leave any extra handoffs for the cancellation check below.
        if moving { try await run("motion.click();") }
        print("Verified arrow movement, aisle limits, nearby chat with Enter and independent search keys.")
        try await run(#"""
        const paths = one('#paths'), visit = one('#visit');
        paths.click();
        if (!pressed(paths) || !one('.scene.show-paths') || !one('#all-paths').getTotalLength())
          return 'paths did not show a walkable network';
        paths.click();
        if (pressed(paths) || one('.scene.show-paths')) return 'paths did not hide';
        if (!cancel.hidden) cancel.click();
        boss.click();
        if (!pressed(visit) || cancel.hidden) return 'manager did not start a visit';
        cancel.click();
        if (pressed(visit) || !cancel.hidden) return 'visit selection not cancelled';
        if (pressed(motion)) {
          visit.click();
          target.click();
          if (!boss.matches('.walking') || !one('#route-line').getAttribute('d')) return 'visit has no route';
          cancel.click();
          if (!cancel.hidden || boss.matches('.walking') || target.matches('.met'))
            return 'manager kept walking after cancellation';
        }
        """#)
        guard chats.isEmpty else { throw Failure(message: "Cancelled visit opened chat") }
        try await run(#"""
        const position = () => boss.style.left + ',' + boss.style.top;
        const start = position();
        one('#visit').click();
        target.click();
        if (!await until(() => target.matches('.met') && !boss.matches('.walking'), 15000) ||
            position() === start || one('#drawer').open || !cancel.hidden)
          return 'manager failed to meet the chosen colleague';
        if (pressed(motion)) motion.click();
        """#)
        try await waitForBridge("Wrong native chat on arrival") { chats == [agentID] }
        print("Verified walkable paths, cancellation and a single native chat handoff on arrival.")

        try await run(#"""
        const cafe = one('#cafe');
        function order(kind) {
          cafe.click();
          const select = one('#modal[open] select#customer');
          if (!select || !one('[data-serve=coffee]') || !one('[data-serve=granola]')) return false;
          select.value = agentID;
          select.dispatchEvent(new Event('change', {bubbles:true}));
          one('[data-serve=' + kind + ']').click();
          return !modal.open && !cancel.hidden && target.matches('.person[data-pose=reach]');
        }
        if (!order('coffee') || !cafe.matches('[data-phase=grind]')) return 'grinder did not start';
        if (!await until(() => cafe.matches('[data-phase=brew]') &&
            target.matches('[data-pose=reach]'))) return 'selected colleague did not brew coffee';
        if (!await until(() => cafe.matches('[data-phase=steam]'))) return 'milk was not steamed';
        if (!await until(() => target.matches('[data-pose=sip]') && cafe.matches('[data-phase=ready]')))
          return 'coffee never served, phase ' + cafe.dataset.phase + ', pose ' + target.dataset.pose;
        cancel.click();
        if (!cancel.hidden || !cafe.matches('[data-phase=idle]')) return 'coffee bar did not reset';
        if (!order('granola') || !await until(() => target.matches('[data-pose=snack]')))
          return 'selected colleague did not eat granola';
        if (!await until(() => cancel.hidden && target.matches('[data-pose=work]')))
          return 'colleague did not return to work';
        """#)
        for index in [0, 16] {
            try await run("""
            one('#appearance').click();
            const choices = modal.querySelectorAll('button[data-look]');
            if (!modal.open || new Set([...choices].map(b => b.dataset.look)).size !== 17)
              return 'incomplete character picker';
            one('#modal button[data-look="\(index)"]').click();
            const face = one('#my-face');
            if (modal.open || !face.src.endsWith('/\(index)-face.webp') ||
                !boss.style.getPropertyValue('--sheet').includes('/\(index).webp') ||
                !await until(() => face.complete && face.naturalWidth > 0))
              return 'manager portrait and model do not match';
            """)
            try await waitForBridge("Manager character preference did not persist") {
                defaults.object(forKey: "ManagerLook") as? Int == index
            }
        }
        if moving {
            try await run("motion.click();")
            try await waitForBridge("Office motion not restored") { !defaults.bool(forKey: "OfficeStill") }
        }
        guard chats == [agentID] else { throw Failure(message: "Unexpected extra chat handoff") }
        print("Verified espresso, granola, return to work and manager appearance selection and reset.")
    }
}
