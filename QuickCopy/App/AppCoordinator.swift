//
//  AppCoordinator.swift
//  xClude
//
//  Central orchestrator wiring menu bar, shortcuts, overlay, capture, OCR/QR,
//  screenshot, screen recording, animation, and toast.
//

import AppKit
import SwiftUI

/// What happens after the user selects a region.
enum CaptureMode {
    case text
    case qrCode
    case screenshot
}

/// Coordinates the full capture / recording workflow for xClude.
@MainActor
final class AppCoordinator: NSObject {
    static let shared = AppCoordinator()

    private let menuBarManager = MenuBarManager()
    private let shortcutManager = ShortcutManager()
    private let overlayManager = OverlayManager()
    private let screenCaptureManager = ScreenCaptureManager()
    private let ocrService = OCRService()
    private let qrService = QRService()
    private let clipboardManager = ClipboardManager()
    private let screenshotService = ScreenshotService()
    private let recordingManager = ScreenRecordingManager()

    private var captureMode: CaptureMode = .text
    private var isCapturing = false
    private var lastRegion: CGRect = .zero
    private var controlsShown = false

    private override init() {
        super.init()
    }

    func start() {
        NSApp.setActivationPolicy(.accessory)

        menuBarManager.delegate = self
        menuBarManager.setup()

        shortcutManager.delegate = self
        shortcutManager.register()

        recordingManager.delegate = self
    }

    func beginCapture(mode: CaptureMode) {
        guard !isCapturing, !recordingManager.isRecording else { return }
        isCapturing = true
        captureMode = mode
        overlayManager.present(delegate: self)
    }

    private func processCapturedImage(_ capture: CaptureResult, region: CGRect) async {
        let cgImage = capture.cgImage

        do {
            switch captureMode {
            case .text:
                // Show Google Lens scan animation while OCR runs
                await withCheckedContinuation { cont in
                    CaptureAnimation.playScan(in: region) { cont.resume() }
                }

                let text = try await ocrService.extractText(from: cgImage)
                guard clipboardManager.copy(text) else {
                    ToastManager.shared.show(.error(message: "No text was detected in that area."))
                    break
                }

                CaptureAnimation.playSuccess(in: region)

                let capturedText = text
                let actions: [ToastAction] = [
                    ToastAction(title: "Read Aloud", icon: "speaker.wave.2") {
                        SpeechService.shared.speak(capturedText,
                                                   rate: AppSettings.shared.speechRate)
                    },
                    ToastAction(title: "Show Text", icon: "doc.text") {
                        TextPreviewWindow.show(capturedText)
                    },
                ]
                ToastManager.shared.show(
                    .success(emoji: "📋", message: "Text Copied"),
                    actions: actions,
                    duration: 5
                )
                if AppSettings.shared.speakCopiedText {
                    SpeechService.shared.speak(text, rate: AppSettings.shared.speechRate)
                }

            case .qrCode:
                await withCheckedContinuation { cont in
                    CaptureAnimation.playScan(in: region) { cont.resume() }
                }
                let payload = try await qrService.detectCode(in: cgImage)
                guard clipboardManager.copy(payload) else {
                    ToastManager.shared.show(.error(message: "No QR code detected."))
                    break
                }
                CaptureAnimation.playSuccess(in: region)
                let preview = payload.count > 40 ? String(payload.prefix(40)) + "…" : payload
                ToastManager.shared.show(.success(emoji: "📷", message: "QR Copied: \(preview)"))

            case .screenshot:
                if AppSettings.shared.copyScreenshotToClipboard {
                    screenshotService.copyToClipboard(cgImage)
                }
                if AppSettings.shared.saveScreenshotToFile {
                    let url = try screenshotService.save(cgImage)
                    CaptureAnimation.playSuccess(in: region)
                    ToastManager.shared.show(.success(emoji: "📸", message: "Saved \(url.lastPathComponent)"))
                } else {
                    CaptureAnimation.playSuccess(in: region)
                    ToastManager.shared.show(.success(emoji: "📸", message: "Screenshot Copied"))
                }
            }
        } catch let error as OCRError {
            ToastManager.shared.show(.error(message: error.localizedDescription))
        } catch let error as QRError {
            ToastManager.shared.show(.error(message: error.localizedDescription))
        } catch let error as ScreenshotError {
            ToastManager.shared.show(.error(message: error.localizedDescription))
        } catch let error as ScreenCaptureError {
            ToastManager.shared.show(.error(message: error.localizedDescription))
        } catch {
            ToastManager.shared.show(.error(message: error.localizedDescription))
        }

        isCapturing = false
    }

    // MARK: - Recording

    func toggleRecording() {
        if recordingManager.isRecording {
            Task { await recordingManager.stopRecording() }
        } else {
            // Show webcam early (during countdown) so the user can frame themselves.
            if AppSettings.shared.showWebcamBubble {
                WebcamBubble.shared.show()
            }
            let count = AppSettings.shared.countdownSeconds
            if count > 0 {
                CountdownOverlay.shared.start(from: count) { [weak self] in
                    self?.beginRecording()
                }
            } else {
                beginRecording()
            }
        }
    }

    private func beginRecording() {
        Task {
            do {
                try await recordingManager.startRecording(
                    includeMicrophone: AppSettings.shared.recordMicrophone,
                    includeSystemAudio: AppSettings.shared.recordSystemAudio
                )
            } catch {
                WebcamBubble.shared.dismiss()
                ToastManager.shared.show(.error(message: error.localizedDescription))
            }
        }
    }

    func openSettings() {
        SettingsWindowController.shared.show()
    }

    func quit() {
        shortcutManager.unregister()
        if recordingManager.isRecording {
            Task { await recordingManager.stopRecording(); NSApp.terminate(nil) }
        } else {
            NSApp.terminate(nil)
        }
    }
}

// MARK: - MenuBarManagerDelegate

extension AppCoordinator: MenuBarManagerDelegate {
    func menuBarDidRequestCaptureText() { beginCapture(mode: .text) }
    func menuBarDidRequestReadQRCode() { beginCapture(mode: .qrCode) }
    func menuBarDidRequestScreenshot() { beginCapture(mode: .screenshot) }
    func menuBarDidRequestToggleRecording() { toggleRecording() }
    func menuBarIsRecording() -> Bool { recordingManager.isRecording }
    func menuBarDidRequestSettings() { openSettings() }
    func menuBarDidRequestQuit() { quit() }
}

// MARK: - ShortcutManagerDelegate

extension AppCoordinator: ShortcutManagerDelegate {
    func shortcutDidTriggerCaptureText() { beginCapture(mode: .text) }
    func shortcutDidTriggerScreenshot() { beginCapture(mode: .screenshot) }
    func shortcutDidTriggerToggleRecording() { toggleRecording() }
}

// MARK: - OverlaySelectionDelegate

extension AppCoordinator: OverlaySelectionDelegate {
    func overlayDidCompleteSelection(region: CGRect) {
        lastRegion = region
        Task {
            do {
                let capture = try await screenCaptureManager.capture(region: region)
                await processCapturedImage(capture, region: region)
            } catch let error as ScreenCaptureError {
                DebugLogger.capture("Capture failed: \(error.localizedDescription)")
                ToastManager.shared.show(.error(message: error.localizedDescription))
                isCapturing = false
            } catch {
                DebugLogger.capture("Capture failed: \(error.localizedDescription)")
                ToastManager.shared.show(.error(message: error.localizedDescription))
                isCapturing = false
            }
        }
    }

    func overlayDidCancel() {
        isCapturing = false
    }
}

// MARK: - ScreenRecordingManagerDelegate

extension AppCoordinator: ScreenRecordingManagerDelegate {
    func recordingStateDidChange(_ state: RecordingState) {
        menuBarManager.updateRecordingState(isRecording: recordingManager.isRecording)
        switch state {
        case .recording(let startedAt):
            if !controlsShown {
                RecordingControlsBar.shared.show(startedAt: startedAt, delegate: self)
                controlsShown = true
                ToastManager.shared.show(.success(emoji: "🔴", message: "Recording Started"))
            } else {
                RecordingControlsBar.shared.setPaused(false)
            }
        case .paused:
            RecordingControlsBar.shared.setPaused(true)
        case .finishing, .idle:
            RecordingControlsBar.shared.dismiss()
            WebcamBubble.shared.dismiss()
            controlsShown = false
        }
    }

    func recordingDidFinish(outputURL: URL) {
        ToastManager.shared.show(.success(emoji: "🎬", message: "Saved \(outputURL.lastPathComponent)"))
        NSWorkspace.shared.activateFileViewerSelecting([outputURL])
    }

    func recordingDidFail(_ error: Error) {
        ToastManager.shared.show(.error(message: error.localizedDescription))
    }
}

// MARK: - RecordingControlsDelegate

extension AppCoordinator: RecordingControlsDelegate {
    func recordingControlsDidRequestStop() {
        Task { await recordingManager.stopRecording() }
    }

    func recordingControlsDidRequestTogglePause() {
        if recordingManager.isPausedState {
            recordingManager.resume()
        } else {
            recordingManager.pause()
        }
    }
}
