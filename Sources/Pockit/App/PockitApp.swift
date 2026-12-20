import AppKit
import Observation
import PockitCore
import SwiftUI

@main
struct PockitEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferencesStore = PreferencesStore()
    private let shelfPersistence = ShelfPersistence()
    private let stagingStorage = StagingStorage()
    private let hotKeyManager = HotKeyManager()
    private let screenshotWatcher = ScreenshotWatcher()
    private var updateManager: UpdateManager!

    private var store: ShelfStore!
    private var dragMonitor: DragMonitor!
    private var panelController: PanelController!
    private var statusBarController: StatusBarController!
    private var settingsWindow: NSWindow?
    private var settingsHostingView: NSHostingView<SettingsView>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar accessory app (no Dock icon)
        NSApp.setActivationPolicy(.accessory)

        let savedPrefs = preferencesStore.load()
        store = ShelfStore(
            preferences: savedPrefs,
            stagedCleaner: stagingStorage
        )

        dragMonitor = DragMonitor(preferencesProvider: { [weak self] in
            self?.store.preferences ?? AppPreferences()
        })

        panelController = PanelController(
            store: store,
            stagingStorage: stagingStorage,
            dragMonitor: dragMonitor
        )
        panelController.onOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }

        statusBarController = StatusBarController(store: store)
        updateManager = UpdateManager()
        statusBarController.onToggleDrawer = { [weak self] in
            self?.panelController.toggleDrawer()
        }
        statusBarController.onPasteClipboard = { [weak self] in
            self?.panelController.pasteFromClipboard()
        }
        statusBarController.onCopyAll = { [weak self] in
            self?.panelController.copyPrimaryItemsToClipboard()
        }
        statusBarController.onClearAll = { [weak self] in
            self?.store.clearAll()
        }
        if updateManager.isConfigured {
            statusBarController.onCheckForUpdates = { [weak self] in
                self?.updateManager.checkForUpdates()
            }
        }
        statusBarController.onOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }
        statusBarController.onQuit = {
            NSApp.terminate(nil)
        }

        panelController.onVisibilityChanged = { [weak self] visible in
            self?.statusBarController.isDrawerVisible = visible
        }

        hotKeyManager.onHotKeyPressed = { [weak self] in
            self?.panelController.toggleDrawer()
        }
        _ = hotKeyManager.register(store.preferences.hotKey)

        dragMonitor.start()
        observeStoreChanges()

        screenshotWatcher.onScreenshotDetected = { [weak self] url in
            self?.panelController.ingestLocalFiles([url], isScreenshotAutoCollect: true)
        }
        if store.preferences.autoCollectScreenshots {
            screenshotWatcher.start()
        }

        if store.preferences.persistShelfAcrossLaunches {
            let savedURLs = shelfPersistence.loadURLs()
            if !savedURLs.isEmpty {
                panelController.ingestLocalFiles(savedURLs, isScreenshotAutoCollect: false)
            }
        }

        // First launch: open the empty shelf once so the user greets Pocket Buddy immediately.
        if !store.preferences.hasCompletedFirstLaunch {
            var updated = store.preferences
            updated.hasCompletedFirstLaunch = true
            store.preferences = updated
            preferencesStore.save(updated)
            panelController.showManually()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if store?.preferences.persistShelfAcrossLaunches == true {
            shelfPersistence.save(items: store.items)
        } else {
            shelfPersistence.clearSavedFile()
        }
        screenshotWatcher.stop()
        dragMonitor?.stop()
        panelController?.teardown()
        hotKeyManager.teardown()
        store?.cleanupOnAppTerminate()
    }

    private func observeStoreChanges() {
        withObservationTracking {
            _ = store.items
            _ = store.preferences.language
            _ = store.preferences.showMenuBarCount
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.statusBarController.refreshAppearance()
                if self.store.preferences.persistShelfAcrossLaunches {
                    self.shelfPersistence.save(items: self.store.items)
                }
                self.refreshSettingsWindowIfOpen()
                self.observeStoreChanges()
            }
        }
    }

    private func applyPreferences(_ updated: AppPreferences) {
        let oldPrefs = preferencesStore.load()
        preferencesStore.save(updated)

        if oldPrefs.drawerEdge != updated.drawerEdge {
            panelController.repositionForEdgeChange()
        }
        if oldPrefs.hotKey != updated.hotKey {
            _ = hotKeyManager.register(updated.hotKey)
        }
        if updated.autoCollectScreenshots && !screenshotWatcher.isRunning {
            screenshotWatcher.start()
        } else if !updated.autoCollectScreenshots && screenshotWatcher.isRunning {
            screenshotWatcher.stop()
        }
        if updated.persistShelfAcrossLaunches {
            shelfPersistence.save(items: store.items)
        } else {
            shelfPersistence.clearSavedFile()
        }
        statusBarController.refreshAppearance()
        refreshSettingsWindowIfOpen()
    }

    private func openSettingsWindow() {
        if let existing = settingsWindow {
            refreshSettingsWindowIfOpen()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = makeSettingsView()
        let hosting = NSHostingView(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 660),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = store.strings.settingsTitle
        window.contentView = hosting
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.settingsWindow = window
        self.settingsHostingView = hosting
    }

    private func refreshSettingsWindowIfOpen() {
        guard let window = settingsWindow else { return }
        window.title = store.strings.settingsTitle
        settingsHostingView?.rootView = makeSettingsView()
    }

    private func makeSettingsView() -> SettingsView {
        SettingsView(
            store: store,
            updateManager: updateManager,
            hasHotKeyConflict: hotKeyManager.hasRegistrationConflict,
            onPreferencesChanged: { [weak self] updated in
                self?.applyPreferences(updated)
            }
        )
    }
}
