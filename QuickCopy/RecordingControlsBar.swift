//
//  RecordingControlsBar.swift
//  xClude
//
//  Floating, always-on-top control bar shown while recording — live elapsed
//  timer, pulsing record dot, pause/resume, and stop (Loom-style).
//

import AppKit
import SwiftUI
import Combine

@MainActor
protocol RecordingControlsDelegate: AnyObject {
    func recordingControlsDidRequestStop()
    func recordingControlsDidRequestTogglePause()
}

@MainActor
final class RecordingControlsBar {
    static let shared = RecordingControlsBar()

    private var panel: NSPanel?
    private weak var delegate: RecordingControlsDelegate?
    private var model: ControlsModel?

    private init() {}

    func show(startedAt: Date, delegate: RecordingControlsDelegate) {
        self.delegate = delegate
        dismiss()

        let model = ControlsModel(startedAt: startedAt)
        self.model = model

        let view = RecordingControlsView(
            model: model,
            onStop: { [weak self] in self?.delegate?.recordingControlsDidRequestStop() },
            onTogglePause: { [weak self] in self?.delegate?.recordingControlsDidRequestTogglePause() }
        )
        let hosting = NSHostingView(rootView: view)
        let size = CGSize(width: 260, height: 56)
        hosting.frame = CGRect(origin: .zero, size: size)

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + 80)

        let panel = NSPanel(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.contentView = hosting
        panel.orderFrontRegardless()

        self.panel = panel
    }

    func setPaused(_ paused: Bool) {
        model?.isPaused = paused
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        model = nil
    }
}

/// Observable state shared with the SwiftUI view.
@MainActor
final class ControlsModel: ObservableObject {
    @Published var isPaused = false
    let startedAt: Date
    init(startedAt: Date) { self.startedAt = startedAt }
}

private struct RecordingControlsView: View {
    @ObservedObject var model: ControlsModel
    let onStop: () -> Void
    let onTogglePause: () -> Void

    @State private var elapsed: TimeInterval = 0
    @State private var pulse = false
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.isPaused ? Color.yellow : Color.red)
                .frame(width: 12, height: 12)
                .opacity(pulse && !model.isPaused ? 0.35 : 1)
                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)

            Text(timeString)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(.white)

            Spacer(minLength: 4)

            // Pause / Resume
            Button(action: onTogglePause) {
                ZStack {
                    Circle().fill(.white.opacity(0.16)).frame(width: 34, height: 34)
                    Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .help(model.isPaused ? "Resume" : "Pause")

            // Stop
            Button(action: onStop) {
                ZStack {
                    Circle().fill(.white.opacity(0.16)).frame(width: 34, height: 34)
                    RoundedRectangle(cornerRadius: 3).fill(.red).frame(width: 13, height: 13)
                }
            }
            .buttonStyle(.plain)
            .help("Stop Recording")
        }
        .padding(.horizontal, 16)
        .frame(width: 260, height: 56)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.black.opacity(0.82))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                }
        }
        .onAppear { pulse = true }
        .onReceive(timer) { _ in
            if !model.isPaused {
                elapsed = Date().timeIntervalSince(model.startedAt)
            }
        }
    }

    private var timeString: String {
        let total = Int(elapsed)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}
