//
//  ToastManager.swift
//  QuickCopy
//
//  Displays a centered, glassmorphism-style floating toast that auto-dismisses.
//

import AppKit
import SwiftUI

/// Toast style variants for success and error feedback.
enum ToastStyle {
    case success(emoji: String, message: String)
    case error(message: String)

    var emoji: String {
        switch self {
        case .success(let emoji, _): return emoji
        case .error: return "⚠️"
        }
    }

    var message: String {
        switch self {
        case .success(_, let message): return message
        case .error(let message): return message
        }
    }
}

/// Presents ephemeral toast notifications in the center of the main screen.
@MainActor
final class ToastManager {
    static let shared = ToastManager()

    private var toastWindow: NSWindow?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(_ style: ToastStyle, duration: TimeInterval = 2) {
        dismissTask?.cancel()
        dismiss()

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let toastView = ToastView(style: style)
        let hostingView = NSHostingView(rootView: toastView)
        hostingView.frame.size = hostingView.intrinsicContentSize

        let windowSize = hostingView.fittingSize
        let origin = CGPoint(
            x: screen.frame.midX - windowSize.width / 2,
            y: screen.frame.midY - windowSize.height / 2
        )

        let window = NSPanel(
            contentRect: CGRect(origin: origin, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.hasShadow = true
        window.contentView = hostingView
        window.orderFrontRegardless()

        toastWindow = window

        dismissTask = Task {
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    func dismiss() {
        toastWindow?.orderOut(nil)
        toastWindow = nil
    }
}

/// SwiftUI content for the glass-style toast pill.
private struct ToastView: View {
    let style: ToastStyle

    var body: some View {
        HStack(spacing: 10) {
            Text(style.emoji)
                .font(.title2)
            Text(style.message)
                .font(.body.weight(.medium))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
        }
    }
}
