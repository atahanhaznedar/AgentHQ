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
            let testingScenes = !offline && (env["TEST_THEME"] == "1" || env["TEST_PREVIEW"] != nil)
            let savedScene = UserDefaults.standard.string(forKey: "OfficeScene")
            if testingScenes { UserDefaults.standard.removeObject(forKey: "OfficeScene") }
            func restoreScene() {
                if testingScenes { UserDefaults.standard.set(savedScene, forKey: "OfficeScene") }
            }
            menu.model.showDashboard?(selected)
            guard let office = current().0, let window = current().1 else { restoreScene(); exit(1) }
            func check(_ expression: String, _ description: String) async throws {
                let value = try await office.view.evaluateJavaScript(expression)
                guard value as? Bool == true else { throw Failure(message: description) }
                print("Verified", description)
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
                        document.querySelector('#scene-name').textContent.trim() === titles['\(scene)'] &&
                        loaded('.room.day-room', '\(scene).webp') && loaded('.room.night-room', '\(scene)-night.webp');
                })()
                """
            }
            func openScenes() async throws {
                try await click("scenery")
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
                try await check(ready, "\(mode) · \(scene) across office, window and panel")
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
                            config.snapshotWidth = 710
                            let image = try await office.view.takeSnapshot(configuration: config)
                            guard let tiff = image.tiffRepresentation,
                                  let bits = NSBitmapImageRep(data: tiff),
                                  let png = bits.representation(using: .png, properties: [:]) else {
                                throw Failure(message: "Preview unavailable")
                            }
                            try png.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
                        }
                        try await save("night")
                        try await pause(2100)
                        try await save("walk")
                        try await chooseLighting("day")
                        try await save("day")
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
                    office.send(.new)
                    try await pause(200)
                    try await check("document.querySelector('#modal').open && document.querySelectorAll('.roster').length === Number(document.querySelector('.stat b').textContent)", "all agents menu")
                    if try await office.view.evaluateJavaScript("!!document.querySelector('.roster')") as? Bool == true {
                        try await check("document.querySelector('.roster').click(); document.querySelector('#drawer').open && !!document.querySelector('#elapsed')", "agent inspector")
                    }
                    office.send(.history)
                    try await pause(200)
                    try await check("!!document.querySelector('#modal[open] #all-events')", "activity menu")
                    office.send(.search)
                    try await pause(200)
                    try await check("document.activeElement?.id === 'search'", "search shortcut")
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
}
