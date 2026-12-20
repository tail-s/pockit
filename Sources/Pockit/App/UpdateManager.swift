import AppKit
import Observation
import Sparkle

/// Coordinates Sparkle 2 automatic updates while ensuring update sheets appear cleanly
/// in front of other windows for a menu-bar (`LSUIElement`) accessory app.
@MainActor
@Observable
final class UpdateManager: NSObject, SPUStandardUserDriverDelegate {
    private var updaterController: SPUStandardUpdaterController?

    private(set) var isConfigured: Bool = false
    var automaticallyChecksForUpdates: Bool = true
    var automaticallyDownloadsUpdates: Bool = false

    var currentVersionDisplay: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.2"
        return "v\(short)"
    }

    var canCheckForUpdates: Bool {
        updaterController?.updater.canCheckForUpdates ?? false
    }

    override init() {
        super.init()
        configureIfBundled()
    }

    private func configureIfBundled() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              let publicKey = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              !publicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            isConfigured = false
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
        self.updaterController = controller
        self.isConfigured = true
        self.automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = controller.updater.automaticallyDownloadsUpdates
    }

    func checkForUpdates() {
        guard let controller = updaterController else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        automaticallyChecksForUpdates = enabled
        updaterController?.updater.automaticallyChecksForUpdates = enabled
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        automaticallyDownloadsUpdates = enabled
        updaterController?.updater.automaticallyDownloadsUpdates = enabled
    }

    // MARK: - SPUStandardUserDriverDelegate

    nonisolated func standardUserDriverWillShowModalAlert() {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
