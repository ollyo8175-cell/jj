//
//  CaptureAnimation.swift
//  xClude
//
//  Google Lens-style scanning animation:
//    Phase 1 — selection region flashes + a horizontal scan line sweeps through
//    Phase 2 — green checkmark pulses to signal success
//

import AppKit
import QuartzCore

@MainActor
enum CaptureAnimation {

    // MARK: - Public API

    /// Show scan animation in `region` (Cocoa bottom-left screen coords), then call `completion`.
    static func playScan(in region: CGRect, completion: @escaping @MainActor () -> Void) {
        guard region.width > 4, region.height > 4 else {
            completion()
            return
        }

        let panel = makeScanPanel(at: region)
        guard let rootView = panel.contentView else { completion(); return }
        rootView.wantsLayer = true
        guard let root = rootView.layer else { completion(); return }

        panel.orderFrontRegardless()

        // ── 1. Dark overlay inside selection ──
        let bg = CALayer()
        bg.frame = root.bounds
        bg.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        root.addSublayer(bg)

        // ── 2. Bright border around selection ──
        let border = CAShapeLayer()
        border.path = CGPath(roundedRect: root.bounds.insetBy(dx: 1, dy: 1),
                             cornerWidth: 4, cornerHeight: 4, transform: nil)
        border.strokeColor = NSColor.white.cgColor
        border.fillColor = NSColor.clear.cgColor
        border.lineWidth = 2
        root.addSublayer(border)

        // ── 3. Horizontal scan line ──
        let scan = CALayer()
        scan.frame = CGRect(x: 0, y: root.bounds.height - 2, width: root.bounds.width, height: 3)
        scan.backgroundColor = NSColor(red: 0.35, green: 0.85, blue: 1.0, alpha: 0.9).cgColor
        scan.shadowColor  = NSColor(red: 0.35, green: 0.85, blue: 1.0, alpha: 1).cgColor
        scan.shadowOpacity = 0.9
        scan.shadowRadius  = 6
        scan.shadowOffset  = .zero
        root.addSublayer(scan)

        let sweep = CABasicAnimation(keyPath: "position.y")
        sweep.fromValue = root.bounds.height - 2
        sweep.toValue   = 2
        sweep.duration  = 0.65
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sweep.fillMode  = .forwards
        sweep.isRemovedOnCompletion = false
        scan.add(sweep, forKey: "sweep")

        // ── 4. "Extracting…" label ──
        let label = CATextLayer()
        let labelH: CGFloat = 22
        label.frame = CGRect(x: 0, y: 4, width: root.bounds.width, height: labelH)
        label.string = "✦  Extracting text…"
        label.fontSize = 11
        label.font = NSFont.systemFont(ofSize: 11, weight: .medium) as CTFont
        label.foregroundColor = NSColor.white.cgColor
        label.alignmentMode = .center
        label.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        label.opacity = 0
        root.addSublayer(label)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1
        fade.beginTime = CACurrentMediaTime() + 0.15
        fade.duration  = 0.2
        fade.fillMode  = .forwards
        fade.isRemovedOnCompletion = false
        label.add(fade, forKey: "fade")

        // ── 5. Completion ──
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            panel.orderOut(nil)
            completion()
        }
    }

    /// Brief green checkmark — shown when text is copied / screenshot saved.
    static func playSuccess(in region: CGRect) {
        guard region.width > 4, region.height > 4 else { return }

        let panel = makeScanPanel(at: region)
        guard let rootView = panel.contentView else { return }
        rootView.wantsLayer = true
        guard let root = rootView.layer else { return }

        panel.orderFrontRegardless()

        let size: CGFloat = min(48, min(root.bounds.width, root.bounds.height) * 0.35)
        let cx = root.bounds.midX, cy = root.bounds.midY

        let circle = CAShapeLayer()
        circle.path = CGPath(ellipseIn: CGRect(x: cx - size/2, y: cy - size/2,
                                               width: size, height: size), transform: nil)
        circle.fillColor   = NSColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1).cgColor
        circle.strokeColor = NSColor.clear.cgColor
        circle.opacity     = 0
        root.addSublayer(circle)

        let check = CAShapeLayer()
        let path  = CGMutablePath()
        let s = size * 0.25
        path.move(to:    CGPoint(x: cx - s,       y: cy))
        path.addLine(to: CGPoint(x: cx - s * 0.2, y: cy - s * 0.8))
        path.addLine(to: CGPoint(x: cx + s,       y: cy + s * 0.9))
        check.path         = path
        check.fillColor    = NSColor.clear.cgColor
        check.strokeColor  = NSColor.white.cgColor
        check.lineWidth    = size * 0.08
        check.lineCap      = .round
        check.lineJoin     = .round
        check.opacity      = 0
        root.addSublayer(check)

        let popIn = CAKeyframeAnimation(keyPath: "opacity")
        popIn.values   = [0, 1, 1, 0]
        popIn.keyTimes = [0, 0.15, 0.7, 1]
        popIn.duration = 0.8
        popIn.fillMode = .forwards
        popIn.isRemovedOnCompletion = false

        circle.add(popIn,                          forKey: "pop")
        check.add(popIn.copy()  as! CAAnimation,   forKey: "pop")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            panel.orderOut(nil)
        }
    }

    // MARK: - Helper

    private static func makeScanPanel(at frame: CGRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }
}
