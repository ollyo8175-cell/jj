//
//  SettingsView.swift
//  xClude
//
//  Preferences: capture, screenshots, recording, text-to-speech, languages.
//

import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section("Shortcuts") {
                shortcutRow("Capture Text", "⌘⇧2")
                shortcutRow("Take Screenshot", "⌘⇧3")
                shortcutRow("Start / Stop Recording", "⌘⇧5")
                Text("Press a shortcut or use the menu bar. For capture and screenshots, drag to select a region.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Screenshots") {
                Toggle("Save screenshot to file", isOn: $settings.saveScreenshotToFile)
                Toggle("Copy screenshot to clipboard", isOn: $settings.copyScreenshotToClipboard)
                Text("Screenshots are saved to Pictures → xClude Screenshots.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Screen Recording") {
                Picker("Countdown before recording", selection: $settings.countdownSeconds) {
                    Text("Off").tag(0)
                    Text("3 seconds").tag(3)
                    Text("5 seconds").tag(5)
                }
                Toggle("Record microphone", isOn: $settings.recordMicrophone)
                Toggle("Record system audio", isOn: $settings.recordSystemAudio)
                Toggle("Show webcam circle (your face)", isOn: $settings.showWebcamBubble)
                if settings.showWebcamBubble {
                    Picker("Webcam size", selection: $settings.webcamSize) {
                        ForEach(WebcamSize.allCases, id: \.self) { size in
                            Text(size.label).tag(size)
                        }
                    }
                    .onChange(of: settings.webcamSize) { _, newValue in
                        WebcamBubble.shared.applySize(newValue)
                    }
                }
                Text("Recordings save as .mp4 to Movies → xClude Recordings. A floating bar lets you pause or stop. The webcam circle is draggable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Capture Feedback") {
                Toggle("Show flash animation on capture", isOn: $settings.captureFlash)
            }

            Section("Text To Speech") {
                Toggle("Read captured text aloud", isOn: $settings.speakCopiedText)
                if settings.speakCopiedText {
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Speech Rate") {
                            Text(String(format: "%.2f", settings.speechRate))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $settings.speechRate, in: 0.1...0.6, step: 0.05)
                        Text("Slower ← → Faster")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("OCR Languages") {
                Text("Auto-detects and copies English, Bangla, Arabic, Hindi, Urdu, Spanish, French, German, Italian, Portuguese, Japanese, Korean, and Chinese (Simplified & Traditional).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                Text("xClude needs Screen Recording permission for capture and recording, and Microphone permission to record your voice.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Screen Recording…") {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                    }
                    Button("Microphone…") {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                    }
                    Button("Camera…") {
                        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
                    }
                }
            }

            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 600)
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) {
            Text(keys).foregroundStyle(.secondary).monospaced()
        }
    }

    private func open(_ urlString: String) {
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }
}

#Preview {
    SettingsView()
}
