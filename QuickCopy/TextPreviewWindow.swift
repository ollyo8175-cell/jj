//
//  TextPreviewWindow.swift
//  xClude
//
//  Shows the full OCR-extracted text in a small scrollable panel.
//

import AppKit
import SwiftUI

@MainActor
enum TextPreviewWindow {
    private static var window: NSWindow?

    static func show(_ text: String) {
        window?.close()

        let view = TextPreviewView(text: text) { window?.close() }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: CGSize(width: 480, height: 340))

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 480, height: 340)),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView,
                        .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Captured Text"
        panel.contentView = hosting
        panel.level = .floating
        panel.center()
        panel.orderFrontRegardless()
        window = panel
    }
}

private struct TextPreviewView: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(text)
                    .font(.body)
                    .textSelection(.enabled)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("Copy Again") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
    }
}
