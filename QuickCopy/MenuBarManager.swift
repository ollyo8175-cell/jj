//
//  MenuBarManager.swift
//  xClude
//
//  Creates the menu bar status item and dropdown menu.
//

import AppKit
import SwiftUI

/// Actions the menu bar can trigger.
@MainActor
protocol MenuBarManagerDelegate: AnyObject {
    func menuBarDidRequestCaptureText()
    func menuBarDidRequestReadQRCode()
    func menuBarDidRequestScreenshot()
    func menuBarDidRequestToggleRecording()
    func menuBarIsRecording() -> Bool
    func menuBarDidRequestSettings()
    func menuBarDidRequestQuit()
}

/// Owns the NSStatusItem and its menu entries.
@MainActor
final class MenuBarManager {
    weak var delegate: MenuBarManagerDelegate?

    private var statusItem: NSStatusItem?
    private var recordItem: NSMenuItem?

    func setup() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = item.button {
            if let image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "xClude") {
                image.isTemplate = true
                button.image = image
            }
            button.toolTip = "xClude"
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(makeItem(title: "Capture Text", action: #selector(captureText), key: "2", modifiers: [.command, .shift]))
        menu.addItem(makeItem(title: "Take Screenshot", action: #selector(screenshot), key: "3", modifiers: [.command, .shift]))
        menu.addItem(makeItem(title: "Read QR Code", action: #selector(readQRCode)))
        menu.addItem(NSMenuItem.separator())

        let rec = makeItem(title: "Start Recording", action: #selector(toggleRecording), key: "5", modifiers: [.command, .shift])
        menu.addItem(rec)
        recordItem = rec

        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeItem(title: "Settings…", action: #selector(openSettings), key: ",", modifiers: [.command]))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeItem(title: "Quit xClude", action: #selector(quit), key: "q", modifiers: [.command]))

        item.menu = menu
        statusItem = item
    }

    /// Reflects the live recording state in the menu + status icon.
    func updateRecordingState(isRecording: Bool) {
        recordItem?.title = isRecording ? "Stop Recording" : "Start Recording"

        if let button = statusItem?.button {
            let symbol = isRecording ? "record.circle.fill" : "text.viewfinder"
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "xClude") {
                image.isTemplate = !isRecording
                button.image = image
                button.contentTintColor = isRecording ? .systemRed : nil
            }
        }
    }

    private func makeItem(title: String, action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = []) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        return item
    }

    @objc private func captureText() { delegate?.menuBarDidRequestCaptureText() }
    @objc private func screenshot() { delegate?.menuBarDidRequestScreenshot() }
    @objc private func readQRCode() { delegate?.menuBarDidRequestReadQRCode() }
    @objc private func toggleRecording() { delegate?.menuBarDidRequestToggleRecording() }
    @objc private func openSettings() { delegate?.menuBarDidRequestSettings() }
    @objc private func quit() { delegate?.menuBarDidRequestQuit() }
}
