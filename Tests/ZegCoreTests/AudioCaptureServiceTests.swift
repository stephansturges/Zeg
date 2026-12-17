@preconcurrency import AVFoundation
import Foundation
import Testing
import ZegAudioBridge
@testable import ZegCore

@Test func inputRouteChangingFrom16To48kHzRejectsTheStaleTap() throws {
    let headset = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let current = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let engine = AVAudioEngine()
    // Use AVFAudio's offline input. This must never open the user's microphone.
    try engine.enableManualRenderingMode(.offline, format: current, maximumFrameCount: 1_024)
    let node = engine.inputNode
    try #require(node.setManualRenderingInputPCMFormat(headset) { _ in nil })
    let attempt = try #require(ZegAudioInput(engine: engine, deviceID: kAudioObjectUnknown))
    defer { attempt.stop() }
    #expect(attempt.sampleRate == 16_000)
    try #require(node.setManualRenderingInputPCMFormat(current) { _ in nil })
    #expect(node.inputFormat(forBus: 0).sampleRate == 48_000)
    #expect(!attempt.prepare(withBufferSize: 1_024) { _, _ in })
}

@Test func audioAccumulatorCapsAtTenMinutesAndSignalsOnce() throws {
    let accumulator = AudioSampleAccumulator(sampleRate: 2, maximumDuration: 3)

    #expect(accumulator.append([0, 1, 2]) == false)
    #expect(accumulator.append([3, 4, 5, 6]) == true)
    #expect(accumulator.append([7, 8]) == false)
    let archive = PCMArchive(accumulator)
    #expect(try archive.trailingSnapshot(maximumDuration: 1.5)?.samples == [3, 4, 5])
    #expect(try archive.finish().samples == [0, 1, 2, 3, 4, 5])
}

@Test func capturedAudioDurationUsesItsActualSampleRate() {
    let audio = CapturedAudio(samples: [0, 0, 0, 0], sampleRate: 2)
    #expect(audio.duration == 2)
}

@Test func audioTapProcessorAppendsMonoWithoutChangingSamples() throws {
    let format = try #require(
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 1,
            interleaved: false
        )
    )
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
    buffer.frameLength = 4
    let channel = try #require(buffer.floatChannelData?[0])
    let samples: [Float] = [0.25, -0.5, 0.75, 1]
    channel.update(from: samples, count: samples.count)
    let accumulator = AudioSampleAccumulator(sampleRate: 48_000, maximumDuration: 1)
    let processor = AudioTapSampleProcessor(initialFrameCapacity: 4)

    #expect(!processor.append(buffer, to: accumulator))
    #expect(accumulator.withSamples { $0 } == [0.25, -0.5, 0.75, 1])
}

@Test func audioTapProcessorReusesMixdownAndSignalsLimitOnce() throws {
    let format = try #require(
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 4,
            channels: 2,
            interleaved: false
        )
    )
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
    buffer.frameLength = 4
    let channels = try #require(buffer.floatChannelData)
    let left: [Float] = [1, 0.5, -1, 0]
    let right: [Float] = [-1, 0.5, 1, 1]
    channels[0].update(from: left, count: left.count)
    channels[1].update(from: right, count: right.count)
    let accumulator = AudioSampleAccumulator(sampleRate: 4, maximumDuration: 1)
    let processor = AudioTapSampleProcessor(initialFrameCapacity: 2)

    #expect(processor.append(buffer, to: accumulator))
    #expect(!processor.append(buffer, to: accumulator))
    #expect(accumulator.withSamples { $0 } == [0, 0.5, 0, 0.5])
}

@Test func audioTapProcessorPreservesLegacyMixdownOperationOrder() throws {
    let format = try #require(
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: false
        )
    )
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
    buffer.frameLength = 4
    let channels = try #require(buffer.floatChannelData)
    let input: [[Float]] = [
        [0.1, .greatestFiniteMagnitude, -0.333_333_34, 0.000_000_1],
        [0.2, .greatestFiniteMagnitude, 0.666_666_7, -0.000_000_2],
    ]
    for channel in input.indices {
        channels[channel].update(from: input[channel], count: input[channel].count)
    }

    // This is the exact arithmetic performed by the former implementation.
    let scale = Float(1) / Float(input.count)
    var expected = [Float](repeating: 0, count: 4)
    for channel in input.indices {
        for frame in expected.indices {
            expected[frame] += input[channel][frame] * scale
        }
    }

    let accumulator = AudioSampleAccumulator(sampleRate: 48_000, maximumDuration: 1)
    let processor = AudioTapSampleProcessor(initialFrameCapacity: 4)

    #expect(!processor.append(buffer, to: accumulator))
    #expect(accumulator.withSamples { $0 } == expected)
}

@Test func resamplerReturnsInputUnchangedAtTargetRate() throws {
    let samples: [Float] = [0, 0.25, -0.5, 1]
    #expect(try PCMResampler.resample(samples, from: 16_000, to: 16_000) == samples)
}

@Test func audioBufferSwapsPreserveTheFullRecordingAtAnUnevenStop() throws {
    let rate = 44_100.0
    let tap = AudioSampleAccumulator(sampleRate: rate, maximumDuration: 2)
    let archive = PCMArchive(tap)
    let input = (0..<54_937).map { Float(sin(Double($0) * 0.045)) }
    for start in stride(from: 0, to: input.count, by: 1_024) {
        input.withUnsafeBufferPointer {
            _ = tap.append(UnsafeBufferPointer(rebasing: $0[start..<min(start + 1_024, input.count)]))
        }
        if start.isMultiple(of: 7 * 1_024) { try archive.update() }
    }
    try archive.update()
    let expected = try PCMResampler.resample(input, from: rate, to: PCMArchive.rate)
    #expect(try archive.finish().samples == expected)
    #expect(tap.sampleCount == input.count)
    #expect(tap.recentRMS() != nil)
    #expect(tap.recentRMS() == nil)
}

@Test func resamplerProducesFiniteMonoSamples() throws {
    let samples = (0..<4_800).map { index in
        Float(sin(Double(index) * 0.03))
    }
    let converted = try PCMResampler.resample(samples, from: 48_000, to: 16_000)
    #expect(converted.count > 1_500)
    #expect(converted.count < 1_700)
    #expect(converted.allSatisfy { $0.isFinite })
}

@Test func rollingPreviewStaysAnchoredAcrossTicksAndStopsDuringQuietWithoutLosingFinalAudio() throws {
    let rate = 16_000
    let tap = AudioSampleAccumulator(sampleRate: Double(rate), maximumDuration: 20)
    let archive = PCMArchive(tap)
    let tick = [Float](repeating: 0.05, count: 4_080)
    let lead = [Float](repeating: 0.05, count: rate * 8)
    tap.append(lead)
    #expect(try archive.trailingSnapshot(maximumDuration: 8)?.startsAtOrigin == true)
    tap.append(tick)
    let first = try #require(try archive.trailingSnapshot(maximumDuration: 8))
    tap.append(tick)
    let next = try #require(try archive.trailingSnapshot(maximumDuration: 8))
    #expect(!first.startsAtOrigin && !next.startsAtOrigin)
    #expect(first.samples.count + tick.count == next.samples.count)
    #expect(next.duration <= 8)

    let quiet = [Float](repeating: 0.0001, count: rate)
    tap.append(quiet)
    #expect(try archive.trailingSnapshot(maximumDuration: 8) == nil)
    let soft = [Float](repeating: 0.0003, count: 640)
    tap.append(soft)
    #expect(try archive.trailingSnapshot(maximumDuration: 8)?.samples.suffix(soft.count).elementsEqual(soft) == true)
    let final = try archive.finish()
    #expect(final.samples == lead + tick + tick + quiet + soft)
}
