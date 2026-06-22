//
//  DebugLogger.swift
//  QuickCopy
//
//  Lightweight debug logging for capture and OCR pipeline diagnosis.
//

import Foundation
import os.log

enum DebugLogger {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.kazi.QuickCopy", category: "QuickCopy")

    static func capture(_ message: String) {
        log.info("[Capture] \(message, privacy: .public)")
        #if DEBUG
        print("[QuickCopy Capture] \(message)")
        #endif
    }

    static func ocr(_ message: String) {
        log.info("[OCR] \(message, privacy: .public)")
        #if DEBUG
        print("[QuickCopy OCR] \(message)")
        #endif
    }

    static func qr(_ message: String) {
        log.info("[QR] \(message, privacy: .public)")
        #if DEBUG
        print("[QuickCopy QR] \(message)")
        #endif
    }

    static func settings(_ message: String) {
        log.info("[Settings] \(message, privacy: .public)")
        #if DEBUG
        print("[QuickCopy Settings] \(message)")
        #endif
    }

    static func recording(_ message: String) {
        log.info("[Recording] \(message, privacy: .public)")
        #if DEBUG
        print("[xClude Recording] \(message)")
        #endif
    }
}
