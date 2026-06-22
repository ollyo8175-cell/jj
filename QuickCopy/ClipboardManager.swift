//
//  ClipboardManager.swift
//  QuickCopy
//
//  Reliable Unicode-safe clipboard copying via NSPasteboard.
//

import AppKit
import UniformTypeIdentifiers

/// Copies strings to the system pasteboard so the user can immediately CMD+V.
struct ClipboardManager {
    /// Copies text to the pasteboard. Returns false (and does nothing) when the
    /// text is empty, so we never clobber the user's clipboard with nothing.
    @discardableResult
    func copy(_ text: String) -> Bool {
        // Never overwrite the clipboard with empty/whitespace-only content.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            DebugLogger.ocr("Clipboard copy skipped: empty text")
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        // Declare BOTH types up front; writing to an undeclared type fails.
        let stringType = NSPasteboard.PasteboardType.string
        let plainTextType = NSPasteboard.PasteboardType(UTType.plainText.identifier)
        pasteboard.declareTypes([stringType, plainTextType], owner: nil)

        // UTF-8 string preserves Bangla, Arabic, CJK, emoji, RTL, etc.
        let ok1 = pasteboard.setString(text, forType: stringType)
        let ok2 = pasteboard.setString(text, forType: plainTextType)

        DebugLogger.ocr("Clipboard written: \(text.count) chars (string:\(ok1) plain:\(ok2))")
        return ok1 || ok2
    }
}
