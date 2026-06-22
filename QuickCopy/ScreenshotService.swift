//
//  ScreenshotService.swift
//  xClude
//
//  Saves a captured region as a PNG file and (optionally) puts the image on
//  the clipboard so it can be pasted directly. Hardened for the App Sandbox.
//

import AppKit
import UniformTypeIdentifiers

enum ScreenshotError: LocalizedError {
    case encodingFailed
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .encodingFailed: return "Could not encode the screenshot."
        case .writeFailed(let m): return "Could not save the screenshot: \(m)"
        }
    }
}

struct ScreenshotService {

    /// Writes the image to disk as PNG and returns the file URL.
    @discardableResult
    func save(_ cgImage: CGImage) throws -> URL {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: cgImage.width, height: cgImage.height)

        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw ScreenshotError.encodingFailed
        }

        let url = try Self.makeOutputURL()
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ScreenshotError.writeFailed(error.localizedDescription)
        }
        DebugLogger.capture("Screenshot saved → \(url.path)")
        return url
    }

    /// Puts the image on the clipboard for immediate paste.
    func copyToClipboard(_ cgImage: CGImage) {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = NSSize(width: cgImage.width, height: cgImage.height)

        let image = NSImage(size: NSSize(width: cgImage.width, height: cgImage.height))
        image.addRepresentation(rep)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    /// Returns a writable destination, preferring ~/Pictures/xClude Screenshots,
    /// falling back to the app's own container if the sandbox blocks Pictures.
    static func makeOutputURL() throws -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = formatter.string(from: Date())
        let fileName = "Screenshot \(stamp).png"

        let fm = FileManager.default

        // Candidate base directories, in order of preference.
        let candidates: [URL] = [
            fm.urls(for: .picturesDirectory, in: .userDomainMask).first,
            fm.urls(for: .downloadsDirectory, in: .userDomainMask).first,
            try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true),
            fm.temporaryDirectory
        ].compactMap { $0 }

        for base in candidates {
            let folder = base.appendingPathComponent("xClude Screenshots", isDirectory: true)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                return folder.appendingPathComponent(fileName)
            } catch {
                continue // try the next candidate
            }
        }

        throw ScreenshotError.writeFailed("No writable location available.")
    }
}
