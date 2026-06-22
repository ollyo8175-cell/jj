//
//  AppSettings.swift
//  xClude
//
//  User preferences persisted via UserDefaults.
//

import AVFoundation
import Foundation

/// Persistent settings for xClude, surfaced in SettingsView.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    private enum Keys {
        static let speakCopiedText = "speakCopiedText"
        static let speechRate = "speechRate"
        static let recordMicrophone = "recordMicrophone"
        static let recordSystemAudio = "recordSystemAudio"
        static let captureFlash = "captureFlash"
        static let saveScreenshotToFile = "saveScreenshotToFile"
        static let copyScreenshotToClipboard = "copyScreenshotToClipboard"
        static let showWebcamBubble = "showWebcamBubble"
        static let countdownSeconds = "countdownSeconds"
        static let webcamSizeRaw = "webcamSizeRaw"
    }

    var speakCopiedText: Bool {
        didSet { UserDefaults.standard.set(speakCopiedText, forKey: Keys.speakCopiedText) }
    }

    /// AVSpeechUtterance rate (0.0–1.0). Default 0.5 is a natural pace.
    var speechRate: Float {
        didSet { UserDefaults.standard.set(speechRate, forKey: Keys.speechRate) }
    }

    /// Include microphone audio in screen recordings.
    var recordMicrophone: Bool {
        didSet { UserDefaults.standard.set(recordMicrophone, forKey: Keys.recordMicrophone) }
    }

    /// Include system (app) audio in screen recordings.
    var recordSystemAudio: Bool {
        didSet { UserDefaults.standard.set(recordSystemAudio, forKey: Keys.recordSystemAudio) }
    }

    /// Show the camera-style flash animation when a capture completes.
    var captureFlash: Bool {
        didSet { UserDefaults.standard.set(captureFlash, forKey: Keys.captureFlash) }
    }

    /// Save screenshots to a file on disk.
    var saveScreenshotToFile: Bool {
        didSet { UserDefaults.standard.set(saveScreenshotToFile, forKey: Keys.saveScreenshotToFile) }
    }

    /// Also place screenshots on the clipboard.
    var copyScreenshotToClipboard: Bool {
        didSet { UserDefaults.standard.set(copyScreenshotToClipboard, forKey: Keys.copyScreenshotToClipboard) }
    }

    /// Show a floating circular webcam preview during recording.
    var showWebcamBubble: Bool {
        didSet { UserDefaults.standard.set(showWebcamBubble, forKey: Keys.showWebcamBubble) }
    }

    /// Seconds to count down before recording starts (0 = no countdown).
    var countdownSeconds: Int {
        didSet { UserDefaults.standard.set(countdownSeconds, forKey: Keys.countdownSeconds) }
    }

    /// Webcam circle size.
    var webcamSize: WebcamSize {
        didSet { UserDefaults.standard.set(webcamSize.rawValue, forKey: Keys.webcamSizeRaw) }
    }

    private init() {
        let defaults = UserDefaults.standard
        speakCopiedText = defaults.object(forKey: Keys.speakCopiedText) as? Bool ?? false
        speechRate = defaults.object(forKey: Keys.speechRate) as? Float ?? AVSpeechUtteranceDefaultSpeechRate
        recordMicrophone = defaults.object(forKey: Keys.recordMicrophone) as? Bool ?? true
        recordSystemAudio = defaults.object(forKey: Keys.recordSystemAudio) as? Bool ?? true
        captureFlash = defaults.object(forKey: Keys.captureFlash) as? Bool ?? true
        saveScreenshotToFile = defaults.object(forKey: Keys.saveScreenshotToFile) as? Bool ?? true
        copyScreenshotToClipboard = defaults.object(forKey: Keys.copyScreenshotToClipboard) as? Bool ?? true
        showWebcamBubble = defaults.object(forKey: Keys.showWebcamBubble) as? Bool ?? false
        countdownSeconds = defaults.object(forKey: Keys.countdownSeconds) as? Int ?? 3
        webcamSize = WebcamSize(rawValue: defaults.object(forKey: Keys.webcamSizeRaw) as? Int ?? 1) ?? .medium
    }
}
