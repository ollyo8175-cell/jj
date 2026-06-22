//
//  SpeechService.swift
//  QuickCopy
//
//  Optional text-to-speech for copied content via AVSpeechSynthesizer.
//

import AVFoundation

/// Speaks extracted text aloud when enabled in Settings.
@MainActor
final class SpeechService: NSObject {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, rate: Float) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        synthesizer.stopSpeaking(at: .immediate)

        let utterance = AVSpeechUtterance(string: text)
        // Clamp to the valid AVSpeechUtterance range to avoid odd playback.
        utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate),
                             AVSpeechUtteranceMaximumSpeechRate)
        utterance.voice = voiceForText(text)

        DebugLogger.settings("Speaking \(text.count) characters at rate \(utterance.rate)")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Picks a voice matching the script of the captured text when possible.
    private func voiceForText(_ text: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()

        // Bangla
        if text.contains(where: { ("\u{0980}"..."\u{09FF}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("bn") }
                ?? AVSpeechSynthesisVoice(language: "bn-BD")
        }
        // Arabic / Urdu
        if text.contains(where: { ("\u{0600}"..."\u{06FF}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("ar") || $0.language.hasPrefix("ur") }
                ?? AVSpeechSynthesisVoice(language: "ar-SA")
        }
        // Hindi (Devanagari)
        if text.contains(where: { ("\u{0900}"..."\u{097F}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("hi") }
                ?? AVSpeechSynthesisVoice(language: "hi-IN")
        }
        // Japanese
        if text.contains(where: { ("\u{3040}"..."\u{30FF}").contains($0) || ("\u{4E00}"..."\u{9FFF}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("ja") }
                ?? AVSpeechSynthesisVoice(language: "ja-JP")
        }
        // Korean
        if text.contains(where: { ("\u{AC00}"..."\u{D7AF}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("ko") }
                ?? AVSpeechSynthesisVoice(language: "ko-KR")
        }
        // Chinese
        if text.contains(where: { ("\u{4E00}"..."\u{9FFF}").contains($0) }) {
            return voices.first { $0.language.hasPrefix("zh") }
                ?? AVSpeechSynthesisVoice(language: "zh-CN")
        }

        return AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {}
