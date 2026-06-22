//
//  CountdownOverlay.swift
//  xClude
//
//  A full-screen 3-2-1 countdown shown before a screen recording begins, so the
//  user has time to prepare. Calls completion when it reaches zero.
//

import AppKit
import SwiftUI

@MainActor
final class CountdownOverlay {
    static let shared = CountdownOverlay()

    private var panel: NSPanel?
    private init() {}

    /// Counts down `from` seconds, then calls `completion`.
    func start(from seconds: Int = 3, completion: @escaping () -> Void) {
        dismiss()

        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            completion(); return
        }

        let view = CountdownView(start: seconds) { [weak self] in
            self?.dismiss()
            completion()
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: screen.frame.size)

        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = hosting
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()

        self.panel = panel
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct CountdownView: View {
    let start: Int
    let onFinish: () -> Void

    @State private var current: Int
    @State private var scale: CGFloat = 0.6
    @State private var opacity: Double = 0

    init(start: Int, onFinish: @escaping () -> Void) {
        self.start = start
        self.onFinish = onFinish
        _current = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()

            Text("\(current)")
                .font(.system(size: 160, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 20)
                .scaleEffect(scale)
                .opacity(opacity)
        }
        .onAppear { tick() }
    }

    private func tick() {
        scale = 0.6
        opacity = 0
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
            scale = 1.0
            opacity = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            withAnimation(.easeIn(duration: 0.15)) { opacity = 0 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if current <= 1 {
                onFinish()
            } else {
                current -= 1
                tick()
            }
        }
    }
}
