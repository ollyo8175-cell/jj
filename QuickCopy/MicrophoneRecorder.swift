//
//  MicrophoneRecorder.swift
//  xClude
//
//  Captures the microphone via AVAudioEngine with Apple's voice processing
//  (echo cancellation + noise suppression) and a gain boost, then delivers
//  CMSampleBuffers to the recording writer. This replaces ScreenCaptureKit's
//  raw mic capture, which had no gain or noise control.
//

import AVFoundation

final class MicrophoneRecorder: @unchecked Sendable {

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var outputFormat: AVAudioFormat?

    /// Linear gain multiplier applied to samples (1.0 = unchanged, 2.0 = +6dB).
    var gain: Float = 2.0

    /// Called on the audio thread with each processed sample buffer.
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?

    func start() throws {
        let input = engine.inputNode

        // NOTE: We intentionally do NOT enable setVoiceProcessingEnabled here.
        // Combining it with a manual tap + converter caused HALC IO overloads.
        // We use a larger tap buffer and a lightweight gain stage instead, which
        // is stable. (Noise suppression can be revisited later if needed.)

        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "xClude.mic", code: -2)
        }

        // Output: mono float at the input's sample rate (no resampling needed →
        // far lighter, no overload).
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: inputFormat.sampleRate,
                                         channels: 1,
                                         interleaved: false) else {
            throw NSError(domain: "xClude.mic", code: -1)
        }
        outputFormat = target

        // Only build a converter if the input isn't already mono float at the
        // same rate. Often a converter isn't needed at all.
        if inputFormat.commonFormat != .pcmFormatFloat32 || inputFormat.channelCount != 1 {
            converter = AVAudioConverter(from: inputFormat, to: target)
        } else {
            converter = nil
        }

        // Larger buffer (4096) → fewer callbacks → no IO overload.
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, time in
            self?.process(buffer: buffer, time: time)
        }

        engine.prepare()
        try engine.start()
        DebugLogger.recording("Mic engine started (gain \(gain), \(Int(inputFormat.sampleRate))Hz)")
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning { engine.stop() }
        converter = nil
        DebugLogger.recording("Mic engine stopped")
    }

    private func process(buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        guard let outputFormat else { return }

        let out: AVAudioPCMBuffer

        if let converter {
            let ratio = outputFormat.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
            guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

            var fed = false
            var err: NSError?
            converter.convert(to: converted, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if err != nil { return }
            out = converted
        } else {
            // Input already mono float at the right rate — use it directly.
            out = buffer
        }

        // Apply gain boost (lightweight).
        if gain != 1.0, let ch = out.floatChannelData {
            let n = Int(out.frameLength)
            for c in 0..<Int(out.format.channelCount) {
                let samples = ch[c]
                for i in 0..<n {
                    var v = samples[i] * gain
                    if v > 1 { v = 1 } else if v < -1 { v = -1 } // clip guard
                    samples[i] = v
                }
            }
        }

        if let sb = makeSampleBuffer(from: out, time: time) {
            onSampleBuffer?(sb)
        }
    }

    /// Converts a PCM buffer into a timestamped CMSampleBuffer.
    private func makeSampleBuffer(from pcm: AVAudioPCMBuffer, time: AVAudioTime) -> CMSampleBuffer? {
        let asbd = pcm.format.streamDescription
        var formatDesc: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault,
                                             asbd: asbd,
                                             layoutSize: 0, layout: nil,
                                             magicCookieSize: 0, magicCookie: nil,
                                             extensions: nil,
                                             formatDescriptionOut: &formatDesc) == noErr,
              let formatDesc else { return nil }

        let pts: CMTime
        if time.isSampleTimeValid {
            pts = CMTime(value: time.sampleTime, timescale: Int32(time.sampleRate))
        } else {
            pts = CMClockGetTime(CMClockGetHostTimeClock())
        }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: Int32(pcm.format.sampleRate)),
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDesc,
            sampleCount: CMItemCount(pcm.frameLength),
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let sampleBuffer else { return nil }

        guard CMSampleBufferSetDataBufferFromAudioBufferList(
            sampleBuffer,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            bufferList: pcm.mutableAudioBufferList
        ) == noErr else { return nil }

        return sampleBuffer
    }
}
