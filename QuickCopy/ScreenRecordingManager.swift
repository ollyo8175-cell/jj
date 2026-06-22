//
//  ScreenRecordingManager.swift
//  xClude
//
//  Loom-style screen recording (macOS 15+). A single SCStream provides screen
//  video, system audio, and microphone audio. Sample buffers are written on the
//  capture queue (NOT the main actor) so frames are never dropped — this is the
//  key to actually capturing video. Supports pause / resume.
//

import AVFoundation
import ScreenCaptureKit
import AppKit

enum RecordingError: LocalizedError {
    case permissionDenied
    case noDisplay
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable it in System Settings → Privacy & Security → Screen Recording, then reopen xClude."
        case .noDisplay:
            return "No display was found to record."
        case .setupFailed(let m):
            return "Could not start recording: \(m)"
        }
    }
}

enum RecordingState: Equatable {
    case idle
    case recording(startedAt: Date)
    case paused
    case finishing
}

@MainActor
protocol ScreenRecordingManagerDelegate: AnyObject {
    func recordingStateDidChange(_ state: RecordingState)
    func recordingDidFinish(outputURL: URL)
    func recordingDidFail(_ error: Error)
}

/// Thread-safe writer that runs entirely on the capture queue. Not actor-isolated
/// because SCStream delivers buffers on a background queue and we must append
/// them synchronously there.
final class RecordingWriter: NSObject, @unchecked Sendable {
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let systemAudioInput: AVAssetWriterInput?
    private let micAudioInput: AVAssetWriterInput?

    private let lock = NSLock()
    private var sessionStarted = false
    private var paused = false
    private var finished = false

    // Pause handling via wall-clock: SCStream PTS uses the host clock, so we
    // measure how long we were paused with the same clock and subtract it from
    // every subsequent buffer. This is reliable even when the screen is static
    // (and no frames arrive) during the pause.
    private var pausedOffset = CMTime.zero
    private var pauseWallStart: CMTime?

    let outputURL: URL

    init(url: URL, width: Int, height: Int, includeSystem: Bool, includeMic: Bool) throws {
        outputURL = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(width * height * 6, 2_000_000),
                AVVideoMaxKeyFrameIntervalKey: 60,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        if writer.canAdd(videoInput) { writer.add(videoInput) }

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 44_100,
            AVEncoderBitRateKey: 128_000
        ]
        if includeSystem {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            a.expectsMediaDataInRealTime = true
            if writer.canAdd(a) { writer.add(a) }
            systemAudioInput = a
        } else { systemAudioInput = nil }

        if includeMic {
            // Mic: mono + higher bitrate gives clearer, louder voice and less
            // stereo-spread hiss than the shared stereo audio settings.
            let micSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 48_000,
                AVEncoderBitRateKey: 192_000
            ]
            let m = AVAssetWriterInput(mediaType: .audio, outputSettings: micSettings)
            m.expectsMediaDataInRealTime = true
            if writer.canAdd(m) { writer.add(m) }
            micAudioInput = m
        } else { micAudioInput = nil }
    }

    func setPaused(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        if value, !paused {
            paused = true
            pauseWallStart = CMClockGetTime(CMClockGetHostTimeClock())
        } else if !value, paused {
            paused = false
            if let started = pauseWallStart {
                let now = CMClockGetTime(CMClockGetHostTimeClock())
                let pausedFor = CMTimeSubtract(now, started)
                if pausedFor > .zero {
                    pausedOffset = CMTimeAdd(pausedOffset, pausedFor)
                }
            }
            pauseWallStart = nil
        }
    }

    /// Returns a copy of the buffer with its presentation timestamp shifted back
    /// by the accumulated paused time, or nil if it can't be retimed.
    private func retimed(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard pausedOffset > .zero else { return sampleBuffer }
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return sampleBuffer }

        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count)
        for i in 0..<count {
            if timings[i].presentationTimeStamp.isValid {
                timings[i].presentationTimeStamp = CMTimeSubtract(timings[i].presentationTimeStamp, pausedOffset)
            }
        }
        var out: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault,
                                                           sampleBuffer: sampleBuffer,
                                                           sampleTimingEntryCount: count,
                                                           sampleTimingArray: &timings,
                                                           sampleBufferOut: &out)
        return status == noErr ? out : nil
    }

    func appendVideo(_ sampleBuffer: CMSampleBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        if writer.status == .unknown {
            writer.startWriting()
            writer.startSession(atSourceTime: pts)
            sessionStarted = true
        }
        guard !paused, writer.status == .writing, sessionStarted,
              videoInput.isReadyForMoreMediaData,
              let buf = retimed(sampleBuffer) else { return }
        videoInput.append(buf)
    }

    func appendSystemAudio(_ sampleBuffer: CMSampleBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished, !paused, sessionStarted, writer.status == .writing,
              let input = systemAudioInput, input.isReadyForMoreMediaData,
              let buf = retimed(sampleBuffer) else { return }
        input.append(buf)
    }

    func appendMic(_ sampleBuffer: CMSampleBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished, !paused, sessionStarted, writer.status == .writing,
              let input = micAudioInput, input.isReadyForMoreMediaData,
              let buf = retimed(sampleBuffer) else { return }
        input.append(buf)
    }

    /// Finishes writing and returns (success, error).
    func finish() async -> (Bool, Error?) {
        lock.lock()
        finished = true
        let started = sessionStarted
        videoInput.markAsFinished()
        systemAudioInput?.markAsFinished()
        micAudioInput?.markAsFinished()
        lock.unlock()

        guard started, writer.status == .writing else {
            return (false, writer.error ?? RecordingError.setupFailed("No frames were captured."))
        }
        await writer.finishWriting()
        return (writer.status == .completed, writer.error)
    }
}

/// Thread-safe box holding the active writer, readable from any thread.
final class WriterHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: RecordingWriter?
    var value: RecordingWriter? {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); _value = newValue; lock.unlock() }
    }
}

@MainActor
final class ScreenRecordingManager: NSObject {

    weak var delegate: ScreenRecordingManagerDelegate?

    private(set) var state: RecordingState = .idle {
        didSet { delegate?.recordingStateDidChange(state) }
    }

    private var stream: SCStream?
    private let sampleQueue = DispatchQueue(label: "com.kazi.xClude.sck")
    nonisolated private let writerHolder = WriterHolder()
    private var startReference: Date?
    private var micRecorder: MicrophoneRecorder?

    private var recordingWriter: RecordingWriter? {
        get { writerHolder.value }
        set { writerHolder.value = newValue }
    }

    var isRecording: Bool {
        switch state { case .recording, .paused: return true; default: return false }
    }
    var isPausedState: Bool { if case .paused = state { return true }; return false }

    // MARK: - Start

    func startRecording(includeMicrophone: Bool, includeSystemAudio: Bool) async throws {
        guard case .idle = state else { return }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw RecordingError.permissionDenied
        }

        guard let display = content.displays.first(where: {
            $0.displayID == (NSScreen.main?.displayID ?? CGMainDisplayID())
        }) ?? content.displays.first else {
            throw RecordingError.noDisplay
        }

        let url = Self.makeOutputURL()
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let w = Int((CGFloat(display.width) * scale).rounded())
        let h = Int((CGFloat(display.height) * scale).rounded())

        do {
            let writer = try RecordingWriter(url: url, width: w, height: h,
                                             includeSystem: includeSystemAudio,
                                             includeMic: includeMicrophone)
            recordingWriter = writer
            try await setupStream(display: display, scale: scale,
                                  includeSystem: includeSystemAudio)

            // Microphone via AVAudioEngine (gain + noise/echo processing).
            if includeMicrophone {
                let mic = MicrophoneRecorder()
                mic.onSampleBuffer = { [weak self] sb in
                    self?.writerHolder.value?.appendMic(sb)
                }
                try mic.start()
                micRecorder = mic
            }
        } catch {
            micRecorder?.stop()
            micRecorder = nil
            recordingWriter = nil
            throw RecordingError.setupFailed(error.localizedDescription)
        }

        startReference = Date()
        state = .recording(startedAt: startReference!)
        DebugLogger.recording("Recording started → \(url.lastPathComponent) (\(w)×\(h))")
    }

    // MARK: - Pause / Resume

    func pause() {
        guard case .recording = state else { return }
        recordingWriter?.setPaused(true)
        state = .paused
    }

    func resume() {
        guard case .paused = state else { return }
        recordingWriter?.setPaused(false)
        state = .recording(startedAt: startReference ?? Date())
    }

    // MARK: - Stop

    func stopRecording() async {
        guard isRecording else { return }
        state = .finishing

        micRecorder?.stop()
        micRecorder = nil

        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil

        let (ok, err) = await recordingWriter?.finish() ?? (false, RecordingError.setupFailed("No recording."))
        let url = recordingWriter?.outputURL
        recordingWriter = nil
        state = .idle

        if ok, let url {
            DebugLogger.recording("Saved → \(url.path)")
            delegate?.recordingDidFinish(outputURL: url)
        } else {
            let e = err ?? RecordingError.setupFailed("Unknown writer error.")
            DebugLogger.recording("Failed: \(e.localizedDescription)")
            delegate?.recordingDidFail(e)
        }
    }

    // MARK: - Stream

    private func setupStream(display: SCDisplay, scale: CGFloat, includeSystem: Bool) async throws {
        let filter = SCContentFilter(display: display, excludingWindows: [])

        let config = SCStreamConfiguration()
        config.width = Int((CGFloat(display.width) * scale).rounded())
        config.height = Int((CGFloat(display.height) * scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 6
        config.showsCursor = true
        config.capturesAudio = includeSystem
        config.sampleRate = 44_100
        config.channelCount = 2

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        if includeSystem {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        }
        try await stream.startCapture()
        self.stream = stream
    }

    // MARK: - Output location

    static func makeOutputURL() -> URL {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = fmt.string(from: Date())

        let base = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory

        let folder = base.appendingPathComponent("xClude Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("Recording \(stamp).mp4")
    }
}

// MARK: - SCStreamDelegate

extension ScreenRecordingManager: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            DebugLogger.recording("Stream stopped: \(error.localizedDescription)")
            if self.isRecording { await self.stopRecording() }
        }
    }
}

// MARK: - SCStreamOutput  (runs on sampleQueue — append directly, no main hop)

extension ScreenRecordingManager: SCStreamOutput {
    nonisolated func stream(_ stream: SCStream,
                            didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }

        // recordingWriter is created before startCapture and cleared after
        // stopCapture, so it is stable for the lifetime of buffer delivery.
        guard let writer = self.writerForOutput() else { return }

        switch type {
        case .screen:
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let statusRaw = attachments.first?[.status] as? Int,
                  let frameStatus = SCFrameStatus(rawValue: statusRaw),
                  frameStatus == .complete else { return }
            writer.appendVideo(sampleBuffer)
        case .audio:
            writer.appendSystemAudio(sampleBuffer)
        @unknown default:
            break
        }
    }

    /// Safely read the writer reference from any thread.
    nonisolated private func writerForOutput() -> RecordingWriter? {
        writerHolder.value
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        guard let n = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return CGMainDisplayID() }
        return CGDirectDisplayID(n.uint32Value)
    }
}
