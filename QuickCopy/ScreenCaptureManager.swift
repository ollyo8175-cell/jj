//
//  ScreenCaptureManager.swift
//  xClude
//
//  Captures a screen region at native resolution using ScreenCaptureKit.
//  Strategy: capture the full display first, then crop — the most reliable approach.
//

import AppKit
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case displayNotFound
    case permissionDenied
    case captureFailed(String)
    case invalidRegion

    var errorDescription: String? {
        switch self {
        case .displayNotFound:
            return "Could not find the display for the selected region."
        case .permissionDenied:
            return "Screen Recording permission is required.\nOpen System Settings → Privacy & Security → Screen Recording and enable xClude."
        case .captureFailed(let m):
            return "Screen capture failed: \(m)"
        case .invalidRegion:
            return "Selected region is too small. Please drag a larger area."
        }
    }
}

struct CaptureResult {
    let cgImage: CGImage
    let scale: CGFloat
}

@MainActor
final class ScreenCaptureManager {

    func capture(region: CGRect) async throws -> CaptureResult {
        guard region.width >= 4, region.height >= 4 else {
            throw ScreenCaptureError.invalidRegion
        }

        // Wait two display-refresh cycles so the overlay window fully composites off screen
        // before ScreenCaptureKit grabs the framebuffer.
        try await Task.sleep(nanoseconds: 120_000_000) // 120 ms ≈ 7 frames at 60 Hz

        guard let screen = screenContaining(region) else {
            throw ScreenCaptureError.displayNotFound
        }

        let scale = screen.backingScaleFactor

        // Shareable content
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw isPermissionError(error) ? ScreenCaptureError.permissionDenied
                                           : ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else {
            throw ScreenCaptureError.displayNotFound
        }

        // Output dimensions = display's native pixel size
        let outW = Int(screen.frame.width  * scale)
        let outH = Int(screen.frame.height * scale)

        guard outW > 0, outH > 0 else {
            throw ScreenCaptureError.captureFailed("Display has zero dimensions.")
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])

        let config = SCStreamConfiguration()
        config.width = outW
        config.height = outH
        // NOTE: Do NOT set sourceRect — the default captures the full display.
        // Setting it to pixel values on a Retina display breaks the capture.
        config.captureResolution = .best
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB

        let fullImage: CGImage
        do {
            fullImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            throw isPermissionError(error) ? ScreenCaptureError.permissionDenied
                                           : ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        // --- Crop to the requested region ---

        // region is in Cocoa screen coords (bottom-left origin).
        // SCK output has top-left origin (macOS CG coordinate space).
        let localX  = region.minX - screen.frame.minX
        let localYFromTop = screen.frame.maxY - region.maxY   // flip Y

        var cropPx = CGRect(
            x: localX       * scale,
            y: localYFromTop * scale,
            width:  region.width  * scale,
            height: region.height * scale
        ).integral

        let imageBounds = CGRect(origin: .zero,
                                 size: CGSize(width: fullImage.width, height: fullImage.height))
        cropPx = cropPx.intersection(imageBounds)

        guard cropPx.width >= 1, cropPx.height >= 1 else {
            throw ScreenCaptureError.captureFailed("Crop is outside display bounds.")
        }

        guard let cropped = fullImage.cropping(to: cropPx) else {
            throw ScreenCaptureError.captureFailed("CGImage crop failed.")
        }

        return CaptureResult(cgImage: cropped, scale: scale)
    }

    // MARK: - Private helpers

    private func screenContaining(_ region: CGRect) -> NSScreen? {
        let center = CGPoint(x: region.midX, y: region.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.screens.first { $0.frame.intersects(region) }
    }

    private func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" && ns.code == -3801 { return true }
        let msg = error.localizedDescription.lowercased()
        return msg.contains("permission") || msg.contains("not authorized") || msg.contains("declined")
    }
}

// MARK: - NSScreen extension

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) } ?? 0
    }
}
