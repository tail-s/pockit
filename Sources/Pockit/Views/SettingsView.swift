import AppKit
import Carbon
import PockitCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var store: ShelfStore
    let updateManager: UpdateManager
    let hasHotKeyConflict: Bool
    let onPreferencesChanged: (AppPreferences) -> Void

    @State private var isRecordingHotKey = false
    @State private var keyMonitor: Any?

    private var strings: PockitStrings { store.strings }

    var body: some View {
        Form {
            // MARK: - General
            Section(strings.sectionGeneral) {
                Picker(strings.drawerPosition, selection: binding(\.drawerEdge)) {
                    Text(strings.edgeRight).tag(DrawerEdge.right)
                    Text(strings.edgeLeft).tag(DrawerEdge.left)
                }
                .pickerStyle(.segmented)

                Picker(strings.postDragAction, selection: binding(\.postDragBehavior)) {
                    Text(strings.postDragKeep).tag(PostDragBehavior.keepItems)
                    Text(strings.postDragHide).tag(PostDragBehavior.hideDrawer)
                    Text(strings.postDragClear).tag(PostDragBehavior.clearItems)
                }

                Toggle(strings.showMenuBarCount, isOn: binding(\.showMenuBarCount))
                Toggle(strings.persistShelfToggle, isOn: binding(\.persistShelfAcrossLaunches))

                Toggle(strings.launchAtLogin, isOn: Binding(
                    get: { store.preferences.launchAtLogin },
                    set: { enabled in
                        updateLaunchAtLogin(enabled)
                    }
                ))
            }

            // MARK: - Triggers
            Section(strings.sectionTriggers) {
                Toggle(strings.edgeAutoOpen, isOn: binding(\.edgeAutoOpenEnabled))

                if store.preferences.edgeAutoOpenEnabled {
                    HStack {
                        Text(strings.edgeDelayLabel)
                        Slider(
                            value: Binding(
                                get: { Double(store.preferences.edgeHoverDelayMs) },
                                set: { val in
                                    var updated = store.preferences
                                    updated.edgeHoverDelayMs = Int(val.rounded())
                                    commit(updated)
                                }
                            ),
                            in: 100...350,
                            step: 10
                        )
                        Text("\(store.preferences.edgeHoverDelayMs)ms")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }

                Toggle(strings.shakeToSummon, isOn: binding(\.shakeToSummonEnabled))

                if store.preferences.shakeToSummonEnabled {
                    Picker(strings.shakeSensitivity, selection: binding(\.shakeSensitivity)) {
                        Text(strings.sensitivityLow).tag(ShakeSensitivity.low)
                        Text(strings.sensitivityMedium).tag(ShakeSensitivity.medium)
                        Text(strings.sensitivityHigh).tag(ShakeSensitivity.high)
                    }
                    .pickerStyle(.segmented)

                    ShakeTestPadView(
                        sensitivity: store.preferences.shakeSensitivity,
                        promptText: strings.shakeTestPrompt,
                        detectedText: strings.shakeTestDetected
                    )
                }

                // Global Shortcut Recorder
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(strings.globalHotKey)
                        Spacer()
                        Button {
                            toggleRecordingHotKey()
                        } label: {
                            Text(
                                isRecordingHotKey
                                    ? strings.hotKeyRecording
                                    : (store.preferences.hotKey?.displayString ?? strings.hotKeyNone)
                            )
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(minWidth: 94)
                        }
                        .buttonStyle(.bordered)
                        .tint(isRecordingHotKey ? .accentColor : nil)

                        Button(strings.hotKeyClear) {
                            stopRecordingHotKey()
                            var updated = store.preferences
                            updated.hotKey = nil
                            commit(updated)
                        }
                        .controlSize(.small)

                        Button(strings.hotKeyReset) {
                            stopRecordingHotKey()
                            var updated = store.preferences
                            updated.hotKey = .defaultToggle
                            commit(updated)
                        }
                        .controlSize(.small)
                    }

                    if hasHotKeyConflict {
                        Label(strings.hotKeyConflictNotice, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            // MARK: - Productivity
            Section(strings.sectionProductivity) {
                Toggle(strings.autoCollectScreenshots, isOn: binding(\.autoCollectScreenshots))
                Toggle(strings.downloadWebImageURLs, isOn: binding(\.downloadDraggedWebImageURLs))
            }

            // MARK: - Pocket Buddy & Display
            Section(strings.sectionBuddy) {
                Toggle(strings.buddyMotion, isOn: binding(\.buddyMotionEnabled))

                if store.preferences.buddyMotionEnabled {
                    Toggle(strings.idleBlink, isOn: binding(\.idleBlinkEnabled))
                }

                Text(strings.reduceMotionNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker(strings.displayLanguage, selection: binding(\.language)) {
                    Text(strings.languageSystem).tag(AppLanguage.system)
                    Text("한국어").tag(AppLanguage.korean)
                    Text("English").tag(AppLanguage.english)
                    Text("日本語").tag(AppLanguage.japanese)
                }
            }

            // MARK: - Software Updates (Sparkle 2)
            Section(strings.sectionUpdates) {
                HStack {
                    Text(strings.currentVersionLabel)
                    Spacer()
                    Text(updateManager.currentVersionDisplay)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button(strings.checkNowButton) {
                        updateManager.checkForUpdates()
                    }
                    .disabled(!updateManager.isConfigured)
                    .controlSize(.small)
                }

                if updateManager.isConfigured {
                    Toggle(strings.autoCheckUpdates, isOn: Binding(
                        get: { updateManager.automaticallyChecksForUpdates },
                        set: { updateManager.setAutomaticallyChecksForUpdates($0) }
                    ))

                    if updateManager.automaticallyChecksForUpdates {
                        Toggle(strings.autoDownloadUpdates, isOn: Binding(
                            get: { updateManager.automaticallyDownloadsUpdates },
                            set: { updateManager.setAutomaticallyDownloadsUpdates($0) }
                        ))
                    }
                } else {
                    Text(strings.updaterNotConfiguredHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 660)
        .onDisappear {
            stopRecordingHotKey()
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppPreferences, T>) -> Binding<T> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { newValue in
                var updated = store.preferences
                updated[keyPath: keyPath] = newValue
                commit(updated)
            }
        )
    }

    private func commit(_ updated: AppPreferences) {
        store.preferences = updated
        onPreferencesChanged(updated)
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        var updated = store.preferences
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            updated.launchAtLogin = enabled
        } catch {
            updated.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
        commit(updated)
    }

    // MARK: - Shortcut Recording

    private func toggleRecordingHotKey() {
        if isRecordingHotKey {
            stopRecordingHotKey()
        } else {
            isRecordingHotKey = true
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 {
                    stopRecordingHotKey()
                    return nil
                }

                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                guard !flags.isEmpty else {
                    NSSound.beep()
                    return nil
                }

                var carbonMods: UInt32 = 0
                if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
                if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
                if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
                if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }

                let label = (event.charactersIgnoringModifiers ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !label.isEmpty else { return nil }

                var updated = store.preferences
                updated.hotKey = HotKeyShortcut(
                    keyCode: UInt32(event.keyCode),
                    carbonModifiers: carbonMods,
                    keyLabel: label.uppercased()
                )
                stopRecordingHotKey()
                commit(updated)
                return nil
            }
        }
    }

    private func stopRecordingHotKey() {
        isRecordingHotKey = false
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

// MARK: - Interactive Shake Sensitivity Test Pad

private struct ShakeTestPadView: View {
    let sensitivity: ShakeSensitivity
    let promptText: String
    let detectedText: String

    @State private var detector = ShakeDetector()
    @State private var didDetect = false
    @State private var resetTask: Task<Void, Never>?

    private var mintColor: Color { Color(red: 0.39, green: 0.90, blue: 0.68) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: didDetect ? "checkmark.circle.fill" : "hand.draw")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(didDetect ? mintColor : .secondary)

            Text(didDetect ? detectedText : promptText)
                .font(.system(size: 11.5, weight: didDetect ? .semibold : .regular))
                .foregroundStyle(didDetect ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(didDetect ? mintColor.opacity(0.18) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(didDetect ? mintColor : Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1.2, dash: didDetect ? [] : [4, 3]))
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                let now = ProcessInfo.processInfo.systemUptime
                if detector.ingest(point: location, timestamp: now, sensitivity: sensitivity) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) {
                        didDetect = true
                    }
                    resetTask?.cancel()
                    resetTask = Task {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            didDetect = false
                        }
                    }
                }
            case .ended:
                detector.reset()
            }
        }
        .onChange(of: sensitivity) { _, _ in
            detector.reset()
            didDetect = false
        }
    }
}
