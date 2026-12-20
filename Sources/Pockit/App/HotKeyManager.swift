import Carbon
import Foundation
import PockitCore

/// Registers a system-wide macOS global shortcut using Carbon's RegisterEventHotKey
/// (requires zero Accessibility / Input Monitoring permissions and reports registration conflicts).
@MainActor
final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let signature: OSType = 0x50434B54 // 'PCKT'
    private let hotKeyIDValue: UInt32 = 1

    private(set) var hasRegistrationConflict: Bool = false
    var onHotKeyPressed: (() -> Void)?

    init() {
        installEventHandler()
    }

    func teardown() {
        unregister()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    @discardableResult
    func register(_ shortcut: HotKeyShortcut?) -> Bool {
        unregister()
        hasRegistrationConflict = false

        guard let shortcut else {
            return true
        }

        let hkID = EventHotKeyID(signature: signature, id: hotKeyIDValue)
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hkID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )

        if status == noErr, let newRef {
            self.hotKeyRef = newRef
            self.hasRegistrationConflict = false
            return true
        } else {
            self.hotKeyRef = nil
            self.hasRegistrationConflict = true
            return false
        }
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let size = MemoryLayout<EventHotKeyID>.size
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                size,
                nil,
                &hkID
            )
            guard status == noErr else { return status }

            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in
                if hkID.signature == manager.signature && hkID.id == manager.hotKeyIDValue {
                    manager.onHotKeyPressed?()
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }
}
