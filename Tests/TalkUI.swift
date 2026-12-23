// Only compiled by --talk-ui-test. Limits office visibility to this test's brand new thread.
import AppKit
import AVFoundation
import Speech
import WebKit
import os

enum TalkUI {
    private static let current = OSAllocatedUnfairLock(initialState: "")
    static func snapshot() throws -> Packet {
        let id = current.withLock { $0 }
        var result: Packet = ["now": Int(Date().timeIntervalSince1970 * 1000), "agents": [Packet](),
                              "projects": [Packet](), "events": [Packet]()]
        if !id.isEmpty {
            let raw = try CodexFeed().snapshot()
            for field in ["agents", "projects", "events"] {
                result[field] = (raw[field] as? [Packet] ?? []).filter {
                    $0[field == "events" ? "agent" : "id"] as? String == id
                }
            }
        }
        return result
    }

    struct Failure: Error { let message: String }
    static func check(_ ok: Bool, _ message: String) throws {
        if !ok { throw Failure(message: message) }
        print("PASS", message)
        fflush(stdout)
    }

    @MainActor static func run(menu: MenuBar, host: TalkHost, open: @escaping (String?) -> Void,
                               office: @escaping () -> LocalOffice?) {
        guard CommandLine.arguments.contains("--live") else { exit(2) }
        Task { @MainActor in
            var created: Conversation?
            var passed = false
            let store = host.store
            UserDefaults.standard.removeObject(forKey: "TalkThreads")
            func sleep(_ ms: UInt64) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }
            do {
                menu.model.showTalk?(nil)
                try await sleep(600)
                try check(host.testWindow?.isVisible == true && office() == nil, "menu chat opens without dashboard")
                host.startChat()
                try await sleep(250)
                guard let draft = store.selected else { throw Failure(message: "no composer") }
                try check(draft.isDraft && draft.directory == nil && draft.canSend && host.testWindow?.attachedSheet == nil,
                          "New chat is ready without a folder picker")
                let code = "Merhaba-" + String(UUID().uuidString.prefix(6))
                draft.draft = "This is a chat transport test. No tools, no files, no other agents. Reply with exactly \(code)"
                await store.send(draft)
                guard let chat = store.selected, !chat.isDraft else { throw Failure(message: draft.notice ?? "no thread") }
                created = chat
                current.withLock { $0 = chat.id }
                try check(chat.draft.isEmpty, chat.notice ?? "signed app connected to Codex")
                for _ in 0..<900 {
                    if chat.active == nil { break }
                    try await sleep(100)
                }
                try check(chat.lastReply.contains(code) && !chat.streaming.isEmpty, "received streamed text in the app")
                let marker = chat.id
                for _ in 0..<60 {
                    if menu.model.feed.agents.contains(where: { $0.id == marker }) { break }
                    try await sleep(200)
                }
                try check(menu.model.feed.agents.contains(where: { $0.id == marker }), "real thread visible in AgentHQ feed")
                host.testWindow?.close()
                open(chat.id)
                try await sleep(1650)
                guard let dashboard = office() else { throw Failure(message: "dashboard") }
                let click = try await dashboard.view.evaluateJavaScript("""
                  (() => {
                    const button = document.querySelector('#drawer[open] [data-talk-open]');
                    if (!button) return false;
                    button.click();
                    return true;
                  })()
                  """)
                try check(click as? Bool == true, "clicked Open chat in the agent inspector")
                try await sleep(700)
                try check(host.testWindow?.isVisible == true && store.selected === chat, "same agent and chat reopened")
                store.state(chat, "listening")
                try await sleep(200)
                let bubble = try await dashboard.view.evaluateJavaScript("document.querySelector('.agent .chat-bubble')?.textContent")
                try check(bubble as? String == "Listening…", "listening bubble")
                store.state(chat, "reply", "<b>plain text</b>")
                try await sleep(200)
                let escaped = try await dashboard.view.evaluateJavaScript("document.querySelector('.chat-bubble')?.textContent === '<b>plain text</b>' && !document.querySelector('.chat-bubble b')")
                try check(escaped as? Bool == true, "reply bubbles render text safely")
                store.state(chat, "idle")
                await store.refresh(chat)
                try check(chat.lines.filter { !$0.user && $0.text.contains(code) }.count == 1, "one reply after timeline refresh")
                try check(!host.voice.busy && !host.voice.listening, "microphone idle throughout the exchange")
                for locale in ["en-US", "tr-TR"] {
                    try check(SFSpeechRecognizer(locale: Locale(identifier: locale)) != nil, "speech recognizer \(locale)")
                    try check(AVSpeechSynthesisVoice(language: locale) != nil, "speech voice \(locale)")
                }
                if let path = ProcessInfo.processInfo.environment["TALK_TEST_PREVIEW"],
                   let view = host.testWindow?.contentView, store.sessions.count == 1,
                   let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: image)
                    try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                passed = true
            } catch { print("FAIL", error) }
            if let created {
                do {
                    _ = try await store.client.request("thread/archive", ["threadId": created.id])
                    print("Archived only the UI test conversation.")
                } catch { print("Test conversation could not be archived.", created.id); passed = false }
            }
            UserDefaults.standard.removeObject(forKey: "TalkThreads")
            fflush(stdout)
            if !passed { host.stop(); exit(1) }
            NSApp.terminate(nil)
        }
    }
}
