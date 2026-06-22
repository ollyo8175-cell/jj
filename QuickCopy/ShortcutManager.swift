//
//  ShortcutManager.swift
//  xClude
//
//  Registers global hotkeys via Carbon:
//    ⌘⇧2 → Capture Text
//    ⌘⇧3 → Take Screenshot
//    ⌘⇧5 → Start/Stop Recording
//

import Carbon
import AppKit

/// Fires when a global xClude shortcut is pressed.
@MainActor
protocol ShortcutManagerDelegate: AnyObject {
    func shortcutDidTriggerCaptureText()
    func shortcutDidTriggerScreenshot()
    func shortcutDidTriggerToggleRecording()
}

/// Registers and dispatches the global keyboard shortcuts.
final class ShortcutManager {
    weak var delegate: ShortcutManagerDelegate?

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?

    private enum Action: UInt32 {
        case captureText = 1
        case screenshot = 2
        case toggleRecording = 3
    }

    private let signature = fourCharCode("XCLD")

    func register() {
        unregister()

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<ShortcutManager>.fromOpaque(userData).takeUnretainedValue()

                var hotKeyID = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                  EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)

                DispatchQueue.main.async {
                    manager.dispatch(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        guard handlerStatus == noErr else { return }

        registerKey(keyCode: UInt32(kVK_ANSI_2), action: .captureText)
        registerKey(keyCode: UInt32(kVK_ANSI_3), action: .screenshot)
        registerKey(keyCode: UInt32(kVK_ANSI_5), action: .toggleRecording)
    }

    private func registerKey(keyCode: UInt32, action: Action) {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            keyCode,
            UInt32(cmdKey | shiftKey),
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr { hotKeyRefs.append(ref) }
    }

    @MainActor
    private func dispatch(id: UInt32) {
        switch Action(rawValue: id) {
        case .captureText: delegate?.shortcutDidTriggerCaptureText()
        case .screenshot: delegate?.shortcutDidTriggerScreenshot()
        case .toggleRecording: delegate?.shortcutDidTriggerToggleRecording()
        case .none: break
        }
    }

    func unregister() {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    deinit {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}

private func fourCharCode(_ string: String) -> OSType {
    var result: OSType = 0
    for byte in string.utf8.prefix(4) {
        result = (result << 8) + OSType(byte)
    }
    return result
}
