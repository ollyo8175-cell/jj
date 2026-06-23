//
//  ToastManager.swift
//  xClude
//
//  Floating action toast. Shows success / error feedback with optional action buttons.
//  Sizing is computed correctly before the window is shown.
//

import AppKit
import SwiftUI

// MARK: - Toast model

enum ToastStyle {
    case success(emoji: String, message: String)
    case error(message: String)

    var emoji: String {
        switch self {
        case .success(let e, _): return e
        case .error:             return "⚠️"
        }
    }
    var message: String {
        switch self {
        case .success(_, let m): return m
        case .error(let m):      return m
        }
    }
    var isError: Bool {
        if case .error = self { return true }
        return false
    }
}

struct ToastAction {
    let title: String
    let icon: String?
    let action: @MainActor () -> Void
}

// MARK: - Manager

@MainActor
final class ToastManager {
    static let shared = ToastManager()

    private var toastWindow: NSWindow?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func show(_ style: ToastStyle,
              actions: [ToastAction] = [],
              duration: TimeInterval = 3) {
        dismissTask?.cancel()
        toastWindow?.orderOut(nil)
        toastWindow = nil

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let toastView = ToastView(style: style, actions: actions) { [weak self] in
            self?.dismiss()
        }

        // ── Correctly size the hosting view BEFORE creating the window ──
        let hostingView = NSHostingView(rootView: toastView)
        // Give it a generous initial frame so SwiftUI can measure content
        hostingView.frame = CGRect(origin: .zero, size: CGSize(width: 600, height: 200))
        hostingView.layoutSubtreeIfNeeded()
        var size = hostingView.fittingSize
        // Safety clamp — fittingSize can rarely return zero before layout
        if size.width < 10 || size.height < 10 {
            size = CGSize(width: 340, height: 72)
        }
        hostingView.frame = CGRect(origin: .zero, size: size)

        let origin = CGPoint(
            x: screen.visibleFrame.midX - size.width  / 2,
            y: screen.visibleFrame.midY - size.height / 2
        )

        let window = NSPanel(
            contentRect: CGRect(origin: origin, size: size),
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
        dismissTask?.cancel()
        dismissTask = nil
        toastWindow?.orderOut(nil)
        toastWindow = nil
    }
}

// MARK: - SwiftUI toast view

private struct ToastView: View {
    let style: ToastStyle
    let actions: [ToastAction]
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Main row
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(style.isError ? Color.red.opacity(0.2) : Color.green.opacity(0.2))
                        .frame(width: 36, height: 36)
                    Text(style.emoji)
                        .font(.title3)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(style.isError ? "Error" : "Done!")
                        .font(.body.weight(.semibold))
                    Text(style.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            // Action buttons row (only when there are actions)
            if !actions.isEmpty {
                Divider()
                    .padding(.horizontal, 12)

                HStack(spacing: 8) {
                    ForEach(actions.indices, id: \.self) { idx in
                        let a = actions[idx]
                        Button {
                            a.action()
                        } label: {
                            HStack(spacing: 5) {
                                if let icon = a.icon {
                                    Image(systemName: icon)
                                        .font(.footnote)
                                }
                                Text(a.title)
                                    .font(.footnote.weight(.medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .frame(minWidth: 300, maxWidth: 420)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
        .padding(4) // room for shadow
    }
}
