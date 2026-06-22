//
//  OCRService.swift
//  QuickCopy
//
//  Vision.framework text recognition with multi-language support and layout-aware output.
//

import AppKit
import Vision

enum OCRError: LocalizedError {
    case invalidImage
    case noTextFound
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "The captured image could not be processed."
        case .noTextFound:
            return "No text was detected in the selection."
        case .recognitionFailed(let message):
            return "Text recognition failed: \(message)"
        }
    }
}

/// Extracts text from images using VNRecognizeTextRequest with layout-aware line ordering.
struct OCRService {
    /// Vision locale identifiers for all requested languages.
    private static let preferredLanguages = [
        "en-US",    // English
        "bn-BD",    // Bangla (Bengali)
        "ar-SA",    // Arabic
        "hi-IN",    // Hindi
        "ur-PK",    // Urdu
        "es-ES",    // Spanish
        "fr-FR",    // French
        "de-DE",    // German
        "it-IT",    // Italian
        "pt-BR",    // Portuguese
        "ja-JP",    // Japanese
        "ko-KR",    // Korean
        "zh-Hans",  // Chinese Simplified
        "zh-Hant",  // Chinese Traditional
    ]

    func extractText(from image: NSImage) async throws -> String {
        guard let cgImage = cgImage(from: image) else {
            throw OCRError.invalidImage
        }
        return try await extractText(from: cgImage)
    }

    func extractText(from cgImage: CGImage) async throws -> String {
        DebugLogger.ocr("Starting OCR on \(cgImage.width)×\(cgImage.height)px image")

        let languages = Self.resolvedRecognitionLanguages()
        DebugLogger.ocr("Recognition languages: \(languages.joined(separator: ", "))")

        return try await withCheckedThrowingContinuation { continuation in
            // Guard against double-resume: Vision's completion handler fires synchronously
            // inside perform(...), but perform can also throw after the handler already ran.
            var resumed = false

            let request = VNRecognizeTextRequest { request, error in
                guard !resumed else { return }
                resumed = true

                if let error {
                    DebugLogger.ocr("Recognition error: \(error.localizedDescription)")
                    continuation.resume(throwing: OCRError.recognitionFailed(error.localizedDescription))
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(throwing: OCRError.recognitionFailed("Unexpected result type."))
                    return
                }

                DebugLogger.ocr("Observations found: \(observations.count)")

                let text = Self.assembleText(from: observations)
                DebugLogger.ocr("Assembled text length: \(text.count) chars, lines: \(text.components(separatedBy: "\n").count)")

                if text.isEmpty {
                    continuation.resume(throwing: OCRError.noTextFound)
                } else {
                    continuation.resume(returning: text)
                }
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages
            request.automaticallyDetectsLanguage = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
            } catch {
                DebugLogger.ocr("Handler error: \(error.localizedDescription)")
                guard !resumed else { return }
                resumed = true
                continuation.resume(throwing: OCRError.recognitionFailed(error.localizedDescription))
            }
        }
    }

    /// Filters preferred languages to those Vision actually supports on this device.
    private static func resolvedRecognitionLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        let supported = (try? request.supportedRecognitionLanguages()) ?? []

        // Log exactly what Vision reports — do not assume support.
        DebugLogger.ocr("Vision supportedRecognitionLanguages(): \(supported.joined(separator: ", "))")

        let resolved = preferredLanguages.filter { supported.contains($0) }
        let unsupported = preferredLanguages.filter { !supported.contains($0) }
        if !unsupported.isEmpty {
            DebugLogger.ocr("Requested but NOT supported by Vision on this device: \(unsupported.joined(separator: ", "))")
        }

        if resolved.isEmpty {
            DebugLogger.ocr("No preferred languages supported; falling back to system default")
            return supported.isEmpty ? ["en-US"] : Array(supported.prefix(14))
        }

        return resolved
    }

    /// Extracts full-resolution CGImage from an NSImage without downscaling.
    private func cgImage(from image: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: image.size)
        if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return cg
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.cgImage
    }

    /// Sorts observations top-to-bottom, groups into lines and paragraphs.
    private static func assembleText(from observations: [VNRecognizedTextObservation]) -> String {
        let recognized = observations.compactMap { observation -> (VNRecognizedTextObservation, String)? in
            guard let string = observation.topCandidates(1).first?.string, !string.isEmpty else {
                return nil
            }
            return (observation, string)
        }

        guard !recognized.isEmpty else { return "" }

        let sorted = recognized.sorted { lhs, rhs in
            let leftY = lhs.0.boundingBox.midY
            let rightY = rhs.0.boundingBox.midY
            if abs(leftY - rightY) > 0.012 {
                return leftY > rightY
            }
            return lhs.0.boundingBox.minX < rhs.0.boundingBox.minX
        }

        var paragraphs: [String] = []
        var currentLine: [String] = []
        var lastY: CGFloat?
        var lastLineHeight: CGFloat = 0.012

        for (observation, string) in sorted {
            let y = observation.boundingBox.midY
            let lineHeight = observation.boundingBox.height

            if let lastY {
                let gap = abs(y - lastY)

                // Paragraph break: large vertical gap relative to line height.
                if gap > max(0.04, lastLineHeight * 1.8) {
                    if !currentLine.isEmpty {
                        paragraphs.append(currentLine.joined(separator: " "))
                        currentLine = []
                    }
                    paragraphs.append("") // blank line between paragraphs
                } else if gap > 0.012 {
                    // New line within same paragraph.
                    if !currentLine.isEmpty {
                        paragraphs.append(currentLine.joined(separator: " "))
                        currentLine = []
                    }
                }
            }

            currentLine.append(string)
            lastY = y
            lastLineHeight = lineHeight
        }

        if !currentLine.isEmpty {
            paragraphs.append(currentLine.joined(separator: " "))
        }

        // Collapse consecutive blank lines to a single blank line.
        var result: [String] = []
        for line in paragraphs {
            if line.isEmpty {
                if result.last != "" { result.append("") }
            } else {
                result.append(line)
            }
        }

        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
