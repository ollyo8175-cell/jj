//
//  WebcamBubble.swift
//  xClude
//
//  Floating, draggable, circular webcam preview (Loom-style). Mirrored like a
//  real mirror, with Small / Medium / Large size options.
//

import AppKit
import AVFoundation

enum WebcamSize: Int, CaseIterable {
    case small = 0, medium, large

    var diameter: CGFloat {
        switch self {
        case .small: return 120
        case .medium: return 180
        case .large: return 260
        }
    }
    var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }
}

@MainActor
final class WebcamBubble: NSObject {
    static let shared = WebcamBubble()

    private var panel: NSPanel?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    private override init() { super.init() }

    func show() {
        dismiss()

        guard let device = AVCaptureDevice.default(for: .video) else {
            DebugLogger.recording("No camera available for webcam bubble")
            ToastManager.shared.show(.error(message: "No camera found for webcam circle."))
            return
        }

        let session = AVCaptureSession()
        session.sessionPreset = .high
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) { session.addInput(input) }
        } catch {
            DebugLogger.recording("Webcam input failed: \(error.localizedDescription)")
            ToastManager.shared.show(.error(message: "Camera access denied. Enable it in Privacy settings."))
            return
        }

        let diameter = AppSettings.shared.webcamSize.diameter

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let origin = CGPoint(x: screen.frame.minX + 40, y: screen.frame.minY + 120)
        let frame = CGRect(origin: origin, size: CGSize(width: diameter, height: diameter))

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.layer?.cornerRadius = diameter / 2
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 3
        container.layer?.borderColor = NSColor.white.cgColor

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = container.bounds
        preview.videoGravity = .resizeAspectFill
        preview.cornerRadius = diameter / 2
        preview.masksToBounds = true

        // Mirror horizontally so it reads like a real mirror (Loom-style).
        if let conn = preview.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }

        container.layer?.addSublayer(preview)
        panel.contentView = container
        panel.orderFrontRegardless()

        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }

        self.session = session
        self.previewLayer = preview
        self.panel = panel
        DebugLogger.recording("Webcam bubble shown (\(Int(diameter))px, mirrored)")
    }

    /// Resize live without restarting the camera.
    func applySize(_ size: WebcamSize) {
        guard let panel, let container = panel.contentView, let preview = previewLayer else { return }
        let d = size.diameter
        var f = panel.frame
        f.size = CGSize(width: d, height: d)
        panel.setFrame(f, display: true)
        container.frame = CGRect(origin: .zero, size: f.size)
        container.layer?.cornerRadius = d / 2
        preview.frame = container.bounds
        preview.cornerRadius = d / 2
    }

    func dismiss() {
        session?.stopRunning()
        session = nil
        previewLayer = nil
        panel?.orderOut(nil)
        panel = nil
    }

    var isShowing: Bool { panel != nil }
}
