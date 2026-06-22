//
//  QRService.swift
//  QuickCopy
//
//  Detects QR codes and barcodes in captured screen regions using Vision.
//

import AppKit
import Vision

enum QRError: LocalizedError {
    case invalidImage
    case noCodeFound
    case detectionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "The captured image could not be processed."
        case .noCodeFound:
            return "No QR code or barcode was detected in the selection."
        case .detectionFailed(let message):
            return "Code detection failed: \(message)"
        }
    }
}

/// Runs VNDetectBarcodesRequest on a captured image and returns the first payload.
struct QRService {
    func detectCode(in image: NSImage) async throws -> String {
        guard let cgImage = cgImage(from: image) else {
            throw QRError.invalidImage
        }
        return try await detectCode(in: cgImage)
    }

    func detectCode(in cgImage: CGImage) async throws -> String {
        DebugLogger.qr("Starting QR detection on \(cgImage.width)×\(cgImage.height)px image")

        return try await withCheckedThrowingContinuation { continuation in
            let request = VNDetectBarcodesRequest { request, error in
                if let error {
                    DebugLogger.qr("Detection error: \(error.localizedDescription)")
                    continuation.resume(throwing: QRError.detectionFailed(error.localizedDescription))
                    return
                }

                guard let observations = request.results as? [VNBarcodeObservation] else {
                    continuation.resume(throwing: QRError.detectionFailed("Unexpected result type."))
                    return
                }

                DebugLogger.qr("Barcode observations: \(observations.count)")

                let payload = observations.compactMap(\.payloadStringValue).first

                if let payload, !payload.isEmpty {
                    DebugLogger.qr("Payload found, length: \(payload.count)")
                    continuation.resume(returning: payload)
                } else {
                    continuation.resume(throwing: QRError.noCodeFound)
                }
            }

            request.symbologies = [.qr, .code128, .code39, .ean13, .ean8, .upce, .dataMatrix, .aztec, .pdf417]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
            } catch {
                DebugLogger.qr("Handler error: \(error.localizedDescription)")
                continuation.resume(throwing: QRError.detectionFailed(error.localizedDescription))
            }
        }
    }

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
}
