//
//  SettingsWindowController.swift
//  QuickCopy
//
//  Manages a dedicated AppKit settings window — required because accessory
//  menu-bar apps cannot reliably open SwiftUI's Settings scene via sendAction.
//

import AppKit
import SwiftUI

/// Opens and focuses the QuickCopy settings window on demand.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    private override init() {
        super.init()
    }

    func show() {
        DebugLogger.settings("Opening settings window")

        if let window {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hostingView = NSHostingView(rootView: SettingsView())
        hostingView.frame.size = CGSize(width: 480, height: 600)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "xClude Settings"
        window.contentView = hostingView
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()

        self.window = window

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        DebugLogger.settings("Settings window closed — returning to accessory mode")
        NSApp.setActivationPolicy(.accessory)
    }
}
