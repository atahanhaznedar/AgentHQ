import AppKit
import CryptoKit

/// Only the updater runs here. An installed fixture reports its own relaunch and exits.
@main @MainActor
final class InstallerHarness: NSObject, NSApplicationDelegate {
    static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--test-key" {
            let key = Curve25519.Signing.PrivateKey()
            try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: "test.key"))
            print(key.publicKey.rawRepresentation.base64EncodedString())
            return
        }
        let delegate = InstallerHarness()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApp.run() }
    }

    private lazy var monitor = UpdateMonitor(lookup: {
        .available(version: "1.6", url: ReleaseChecker.releasesURL.appendingPathComponent("tag/v1.6"))
    })

    private func finish(_ message: String) {
        let result = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("result")
        try! message.write(to: result, atomically: true, encoding: .utf8)
        NSApp.terminate(self)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ReleaseChecker.installedVersion == "1.6" {
            finish("relaunched")
            return
        }
        monitor.check()
        Task {
            var clicked = false
            var retry = CommandLine.arguments.contains("--retry")
            for _ in 0..<600 {
                if !clicked, monitor.available != nil {
                    clicked = true
                    monitor.install()
                    monitor.install() // Double-click and scheduled checks cannot start a second request.
                    monitor.check()
                    precondition(monitor.installing && !monitor.checking)
                }
                if clicked, !monitor.installing, let issue = monitor.issue {
                    if retry {
                        precondition(monitor.notice == "Retry & Restart · 1.6")
                        retry = false
                        try await Task.sleep(nanoseconds: 300_000_000)
                        monitor.install()
                        continue
                    }
                    finish("rejected: \(issue)")
                    return
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            finish("timeout: \(monitor.notice)")
        }
    }
}
