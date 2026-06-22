//
//  CaptureAnimation.swift
//  xClude
//
//  Plays a camera-style flash + shrink "shutter" animation over the captured
//  region the moment a screenshot or text capture completes.
//

import AppKit
import QuartzCore

@MainActor
enum CaptureAnimation {

    /// Flash the selected region with a quick white pulse + border snap.
    /// `region` is in global (Cocoa, bottom-left origin) screen coordinates.
    static func playFlash(in region: CGRect) {
        guard region.width > 1, region.height > 1 else { return }

        let panel = NSPanel(
            contentRect: region,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let view = NSView(frame: NSRect(origin: .zero, size: region.size))
        view.wantsLayer = true
        let layer = view.layer!
        layer.backgroundColor = NSColor.white.cgColor
        layer.borderColor = NSColor.white.cgColor
        layer.borderWidth = 2
        layer.cornerRadius = 4
        layer.opacity = 0
        panel.contentView = view
        panel.orderFrontRegardless()

        // Flash up then fade out.
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0.0, 0.85, 0.0]
        flash.keyTimes = [0, 0.25, 1]
        flash.duration = 0.32
        flash.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeIn)
        ]

        // Subtle scale-in shutter feel.
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1.04
        scale.toValue = 1.0
        scale.duration = 0.32
        scale.timingFunction = CAMediaTimingFunction(name: .easeOut)

        layer.add(flash, forKey: "flash")
        layer.add(scale, forKey: "scale")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            panel.orderOut(nil)
        }
    }
}
