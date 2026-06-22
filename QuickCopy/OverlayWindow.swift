//
//  OverlayWindow.swift
//  QuickCopy
//
//  Fullscreen transparent overlay for click-and-drag region selection.
//

import AppKit

/// Called when the user finishes (or cancels) a region selection.
protocol OverlaySelectionDelegate: AnyObject {
    func overlayDidCompleteSelection(region: CGRect)
    func overlayDidCancel()
}

/// Manages per-display overlay windows with crosshair cursor and selection rectangle.
@MainActor
final class OverlayManager {
    private var overlayWindows: [OverlayWindow] = []
    private weak var delegate: OverlaySelectionDelegate?
    private var cursorPushed = false

    func present(delegate: OverlaySelectionDelegate) {
        dismiss()
        self.delegate = delegate

        for screen in NSScreen.screens {
            let window = OverlayWindow(screen: screen, manager: self)
            overlayWindows.append(window)
            window.orderFrontRegardless()
        }

        overlayWindows.first?.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
        cursorPushed = true
    }

    func dismiss() {
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
        overlayWindows.forEach { $0.orderOut(nil) }
        overlayWindows.removeAll()
    }

    fileprivate func completeSelection(region: CGRect, on screen: NSScreen) {
        dismiss()
        delegate?.overlayDidCompleteSelection(region: region)
    }

    fileprivate func cancel() {
        dismiss()
        delegate?.overlayDidCancel()
    }
}

/// Borderless fullscreen window covering a single display.
private final class OverlayWindow: NSWindow {
    private let overlayView: OverlaySelectionView

    init(screen: NSScreen, manager: OverlayManager) {
        let view = OverlaySelectionView(screen: screen, manager: manager)
        overlayView = view

        super.init(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        contentView = view
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        makeFirstResponder(overlayView)
    }
}

/// Draws the dimmed overlay, animated selection rect, and tracks mouse drags.
private final class OverlaySelectionView: NSView {
    private weak var manager: OverlayManager?
    private let screen: NSScreen

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var selectionLayer: CAShapeLayer?

    init(screen: NSScreen, manager: OverlayManager) {
        self.screen = screen
        self.manager = manager
        super.init(frame: screen.frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        dirtyRect.fill()
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
        dragCurrent = dragStart
        updateSelectionLayer()
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        updateSelectionLayer()
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else {
            manager?.cancel()
            return
        }

        let end = convert(event.locationInWindow, from: nil)
        let localRect = rectFromPoints(start, end)

        guard localRect.width >= 4, localRect.height >= 4 else {
            manager?.cancel()
            return
        }

        let globalRect = CGRect(
            x: screen.frame.origin.x + localRect.origin.x,
            y: screen.frame.origin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )

        manager?.completeSelection(region: globalRect, on: screen)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            manager?.cancel()
            return
        }
        super.keyDown(with: event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private func rectFromPoints(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(a.x - b.x),
            height: abs(a.y - b.y)
        )
    }

    private func updateSelectionLayer() {
        guard let start = dragStart, let current = dragCurrent else { return }

        let rect = rectFromPoints(start, current)

        if selectionLayer == nil {
            let layer = CAShapeLayer()
            layer.fillColor = NSColor.white.withAlphaComponent(0.08).cgColor
            layer.strokeColor = NSColor.white.cgColor
            layer.lineWidth = 2
            layer.lineDashPattern = [6, 4]
            self.layer?.addSublayer(layer)
            selectionLayer = layer
        }

        let path = CGPath(rect: rect, transform: nil)
        selectionLayer?.path = path

        // Subtle pulse animation on the selection border.
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0.7
        animation.toValue = 1.0
        animation.duration = 0.6
        animation.autoreverses = true
        animation.repeatCount = .infinity
        selectionLayer?.add(animation, forKey: "pulse")
    }
}
