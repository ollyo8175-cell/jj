//
//  OverlayWindow.swift
//  xClude
//
//  Fullscreen transparent overlay for click-and-drag region selection.
//  Google Lens-style: dark dim + animated corner brackets + dashed selection border.
//

import AppKit
import QuartzCore

// MARK: - Delegate

protocol OverlaySelectionDelegate: AnyObject {
    func overlayDidCompleteSelection(region: CGRect)
    func overlayDidCancel()
}

// MARK: - OverlayManager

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

    func completeSelection(region: CGRect) {
        dismiss()
        delegate?.overlayDidCompleteSelection(region: region)
    }

    func cancel() {
        dismiss()
        delegate?.overlayDidCancel()
    }
}

// MARK: - OverlayWindow

final class OverlayWindow: NSWindow {
    init(screen: NSScreen, manager: OverlayManager) {
        let view = OverlaySelectionView(screen: screen, manager: manager)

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
        makeFirstResponder(contentView)
    }
}

// MARK: - OverlaySelectionView

@MainActor
final class OverlaySelectionView: NSView {
    private weak var manager: OverlayManager?
    private let screen: NSScreen

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?

    // CA layers
    private var selectionLayer: CALayer?
    private var dashBorderLayer: CAShapeLayer?
    private var dimLayer: CALayer?

    init(screen: NSScreen, manager: OverlayManager) {
        self.screen = screen
        self.manager = manager
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        setupDimLayer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Setup

    private func setupDimLayer() {
        guard let rootLayer = layer else { return }
        rootLayer.backgroundColor = NSColor.clear.cgColor

        let dim = CALayer()
        dim.frame = rootLayer.bounds
        dim.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        dim.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        rootLayer.addSublayer(dim)
        dimLayer = dim
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        // Background is handled via CALayer; nothing to draw with NSGraphicsContext.
    }

    // MARK: Mouse Events

    override func mouseDown(with event: NSEvent) {
        dragStart = localPoint(from: event)
        dragCurrent = dragStart
        updateSelectionLayers()
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = localPoint(from: event)
        updateSelectionLayers()
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else {
            manager?.cancel()
            return
        }

        let end = localPoint(from: event)
        let localRect = rect(from: start, to: end)

        guard localRect.width >= 4, localRect.height >= 4 else {
            manager?.cancel()
            return
        }

        // Convert view-local rect to global Cocoa screen coordinates
        let globalOrigin = CGPoint(
            x: screen.frame.origin.x + localRect.origin.x,
            y: screen.frame.origin.y + localRect.origin.y
        )
        let globalRect = CGRect(origin: globalOrigin, size: localRect.size)

        manager?.completeSelection(region: globalRect)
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

    // MARK: Layer Updates

    private func updateSelectionLayers() {
        guard let start = dragStart, let current = dragCurrent else { return }
        guard let rootLayer = layer else { return }

        let selRect = rect(from: start, to: current)

        // --- dim layer: mask out the selection so it stays clear ---
        if let dim = dimLayer {
            let maskLayer = CAShapeLayer()
            let fullPath = CGMutablePath()
            fullPath.addRect(rootLayer.bounds)
            fullPath.addRect(selRect)
            maskLayer.path = fullPath
            maskLayer.fillRule = .evenOdd
            dim.mask = maskLayer
        }

        // --- selection highlight ---
        if selectionLayer == nil {
            let sel = CALayer()
            sel.backgroundColor = NSColor.white.withAlphaComponent(0.05).cgColor
            rootLayer.addSublayer(sel)
            selectionLayer = sel
        }
        selectionLayer?.frame = selRect

        // --- corner brackets ---
        rootLayer.sublayers?.removeAll(where: { $0.name == "bracket" })
        drawCornerBrackets(in: selRect, on: rootLayer)

        // --- animated dashed border ---
        if dashBorderLayer == nil {
            let dash = CAShapeLayer()
            dash.fillColor = NSColor.clear.cgColor
            dash.strokeColor = NSColor.white.withAlphaComponent(0.7).cgColor
            dash.lineWidth = 1.5
            dash.lineDashPattern = [8, 5]
            rootLayer.addSublayer(dash)
            dashBorderLayer = dash

            let march = CABasicAnimation(keyPath: "lineDashPhase")
            march.fromValue = 0
            march.toValue = 26
            march.duration = 0.7
            march.repeatCount = .infinity
            dash.add(march, forKey: "march")
        }
        dashBorderLayer?.path = CGPath(rect: selRect, transform: nil)
    }

    private func drawCornerBrackets(in rect: CGRect, on rootLayer: CALayer) {
        let len: CGFloat = min(18, min(rect.width, rect.height) * 0.2)
        let thick: CGFloat = 2.5
        let color = NSColor.white.cgColor

        let corners: [(CGPoint, CGPoint, CGPoint)] = [
            // top-left
            (CGPoint(x: rect.minX, y: rect.maxY - len),
             CGPoint(x: rect.minX, y: rect.maxY),
             CGPoint(x: rect.minX + len, y: rect.maxY)),
            // top-right
            (CGPoint(x: rect.maxX - len, y: rect.maxY),
             CGPoint(x: rect.maxX, y: rect.maxY),
             CGPoint(x: rect.maxX, y: rect.maxY - len)),
            // bottom-left
            (CGPoint(x: rect.minX + len, y: rect.minY),
             CGPoint(x: rect.minX, y: rect.minY),
             CGPoint(x: rect.minX, y: rect.minY + len)),
            // bottom-right
            (CGPoint(x: rect.maxX, y: rect.minY + len),
             CGPoint(x: rect.maxX, y: rect.minY),
             CGPoint(x: rect.maxX - len, y: rect.minY)),
        ]

        for (a, b, c) in corners {
            let path = CGMutablePath()
            path.move(to: a)
            path.addLine(to: b)
            path.addLine(to: c)

            let shape = CAShapeLayer()
            shape.path = path
            shape.fillColor = NSColor.clear.cgColor
            shape.strokeColor = color
            shape.lineWidth = thick
            shape.lineCap = .round
            shape.name = "bracket"
            rootLayer.addSublayer(shape)
        }
    }

    // MARK: Helpers

    private func localPoint(from event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x), y: min(a.y, b.y),
            width: abs(a.x - b.x), height: abs(a.y - b.y)
        )
    }
}
