import Foundation
import Sparkle

/// Own one updater across retries. The menu owns consent and displays progress
/// even if its popover closes during the download.
@MainActor
final class UpdateInstaller {
    private let driver = MenuUpdateDriver()
    private var updater: SPUUpdater?

    func begin(version: String, progress: @escaping (String) -> Void, failed: @escaping (String) -> Void) {
        guard let installed = ReleaseChecker.components(ReleaseChecker.installedVersion),
              let target = ReleaseChecker.components(version), installed.lexicographicallyPrecedes(target) else {
            failed("The release changed. Check for updates again.")
            return
        }
        if updater == nil {
            let client = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
            do {
                try client.start()
                updater = client
            } catch {
                failed("Couldn’t start the updater. Run AgentHQ from Applications.")
                return
            }
        }
        guard let updater, updater.canCheckForUpdates, !updater.sessionInProgress else {
            failed("The updater is busy. Try again shortly.")
            return
        }
        driver.request(version: version, progress: progress, failed: failed)
        updater.checkForUpdates()
    }
}

/// Sparkle verifies the feed, archive and extracted app, replaces the bundle
/// and relaunches. Only an explicit click for the exact offered version can install.
@MainActor
private final class MenuUpdateDriver: NSObject, SPUUserDriver {
    private var version: String?
    private var approved = false
    private var expected: UInt64 = 0
    private var received: UInt64 = 0
    private var progress: ((String) -> Void)?
    private var failed: ((String) -> Void)?

    func request(version: String, progress: @escaping (String) -> Void, failed: @escaping (String) -> Void) {
        self.version = version
        self.progress = progress
        self.failed = failed
        approved = false
    }

    private func finish(_ message: String?) {
        let report = failed
        version = nil
        approved = false
        progress = nil
        failed = nil
        if let message { report?(message) }
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        progress?("Verifying update…")
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard let version, state.userInitiated, item.signingValidationStatus == .succeeded,
              !item.isInformationOnlyUpdate, item.installationType == "application",
              item.displayVersionString == version,
              let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let build = UInt(current), let next = UInt(item.versionString), next > build,
              item.fileURL == ReleaseChecker.releasesURL.appendingPathComponent("download/v\(version)/AgentHQ-Mac-arm64.zip")
        else {
            finish("Couldn’t verify this release. Check for updates again.")
            reply(.skip)
            return
        }
        approved = true
        reply(.install)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        finish("No compatible update found. Check for updates again.")
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        #if INSTALLER_TEST
        NSLog("Installer test error: %@", String(describing: error))
        #endif
        finish(failureMessage(error as NSError))
        acknowledgement()
    }

    private func failureMessage(_ error: NSError) -> String {
        var cause: NSError? = error
        while let current = cause {
            if current.domain == SUSparkleErrorDomain, let code = Int32(exactly: current.code) {
                switch SUError(rawValue: code) {
                case .validationError, .signatureError, .notValidUpdateError:
                    return "Update blocked. The release couldn’t be verified."
                case .runningTranslocated, .runningFromDiskImageError:
                    return "Move AgentHQ to Applications and reopen it to update."
                case .installationWriteNoPermissionError, .authenticationFailure:
                    return "AgentHQ needs permission to update in this folder."
                case .downloadError:
                    return "Download failed. Check your connection and retry."
                default: break
                }
            }
            cause = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return "Update failed. Try again or open releases from settings."
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        expected = 0
        received = 0
        progress?("Downloading…")
    }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) { expected = length }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard expected > 0 else { return }
        let percent = Int(min(1, Double(received) / Double(expected)) * 100)
        progress?("Downloading \(percent)%")
    }

    func showDownloadDidStartExtractingUpdate() { progress?("Preparing update…") }
    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard approved else { reply(.skip); return }
        progress?("Restarting AgentHQ…")
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {
        progress?("Restarting AgentHQ…")
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        finish(nil)
        acknowledgement()
    }

    func dismissUpdateInstallation() {
        finish("Update interrupted. Try again.")
    }
}
