//
//  ScreenCaptureManager.swift
//  QuickCopy
//
//  Captures a screen region using ScreenCaptureKit with Retina and multi-monitor support.
//  Strategy: capture the full display, then crop — avoids invalid sourceRect errors.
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
            return "Screen Recording permission is required. Enable it in System Settings → Privacy & Security → Screen Recording."
        case .captureFailed(let message):
            return "Screen capture failed: \(message)"
        case .invalidRegion:
            return "The selected region is too small. Drag a larger area."
        }
    }
}

/// Result of a screen capture including the native-resolution image.
struct CaptureResult {
    let cgImage: CGImage
    let scale: CGFloat
}

/// Captures a user-selected rectangle from the correct display at native resolution.
@MainActor
final class ScreenCaptureManager {
    private let minimumRegionSize: CGFloat = 4

    func capture(region: CGRect) async throws -> CaptureResult {
        guard region.width >= minimumRegionSize, region.height >= minimumRegionSize else {
            throw ScreenCaptureError.invalidRegion
        }

        // Brief pause so the overlay window finishes compositing off-screen before capture.
        // Without this, the selection overlay is visible in the captured image.
        try await Task.sleep(nanoseconds: 80_000_000) // 80 ms

        guard let screen = screenContaining(region: region) else {
            DebugLogger.capture("No display found for region \(region)")
            throw ScreenCaptureError.displayNotFound
        }

        let scale = screen.backingScaleFactor
        let displayID = screen.displayID
        let displayFrame = screen.frame

        DebugLogger.capture(
            "Region cocoa=\(region) screen=\(displayFrame) scale=\(scale) displayID=\(displayID)"
        )

        // Crop rect in display-local points (top-left origin for pixel math).
        let localX = region.minX - displayFrame.minX
        let localYTop = displayFrame.maxY - region.maxY
        let cropInPoints = CGRect(x: localX, y: localYTop, width: region.width, height: region.height)

        DebugLogger.capture("Crop in display points (top-left origin)=\(cropInPoints)")

        // Full-display ScreenCaptureKit capture + crop (avoids invalid sourceRect errors).
        let result = try await captureFullDisplayAndCrop(
            displayID: displayID,
            screen: screen,
            cropInPoints: cropInPoints,
            scale: scale
        )
        DebugLogger.capture(
            "SCK crop succeeded — output \(result.cgImage.width)×\(result.cgImage.height)px"
        )
        return result
    }

    // MARK: - ScreenCaptureKit (full display + crop)

    private func captureFullDisplayAndCrop(
        displayID: CGDirectDisplayID,
        screen: NSScreen,
        cropInPoints: CGRect,
        scale: CGFloat
    ) async throws -> CaptureResult {
        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if isPermissionError(error) { throw ScreenCaptureError.permissionDenied }
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        guard let display = shareableContent.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenCaptureError.displayNotFound
        }

        let pixelWidth = Int((screen.frame.width * scale).rounded())
        let pixelHeight = Int((screen.frame.height * scale).rounded())

        guard pixelWidth > 0, pixelHeight > 0 else {
            throw ScreenCaptureError.captureFailed("Invalid display dimensions.")
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = pixelWidth
        configuration.height = pixelHeight
        // Do NOT set sourceRect — the default captures the entire display.
        // Setting it to pixel dimensions caused ScreenCaptureKit to throw on Retina displays
        // because sourceRect uses the display's point coordinate space, not pixels.
        configuration.captureResolution = .best
        configuration.showsCursor = false

        DebugLogger.capture("SCK full-display capture \(pixelWidth)×\(pixelHeight)px")

        let fullImage: CGImage
        do {
            fullImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            if isPermissionError(error) { throw ScreenCaptureError.permissionDenied }
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }

        // Convert crop to pixel coordinates and clamp to image bounds.
        var cropPixels = CGRect(
            x: cropInPoints.origin.x * scale,
            y: cropInPoints.origin.y * scale,
            width: cropInPoints.width * scale,
            height: cropInPoints.height * scale
        ).integral

        let imageBounds = CGRect(x: 0, y: 0, width: fullImage.width, height: fullImage.height)
        cropPixels = cropPixels.intersection(imageBounds)

        guard cropPixels.width >= 1, cropPixels.height >= 1 else {
            DebugLogger.capture("Crop rect empty after clamp: \(cropPixels) in \(imageBounds)")
            throw ScreenCaptureError.captureFailed("Crop region is outside display bounds.")
        }

        DebugLogger.capture("Cropping to pixels \(cropPixels)")

        guard let cropped = fullImage.cropping(to: cropPixels) else {
            throw ScreenCaptureError.captureFailed("Failed to crop captured image.")
        }

        return CaptureResult(cgImage: cropped, scale: scale)
    }

    // MARK: - Helpers

    private func screenContaining(region: CGRect) -> NSScreen? {
        let center = CGPoint(x: region.midX, y: region.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.screens.first { $0.frame.intersects(region) }
    }

    private func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain,
           nsError.code == SCStreamError.userDeclined.rawValue {
            return true
        }
        let message = error.localizedDescription.lowercased()
        return message.contains("permission")
            || message.contains("not authorized")
            || message.contains("declined")
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        guard let screenNumber = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return 0
        }
        return CGDirectDisplayID(screenNumber.uint32Value)
    }
}
