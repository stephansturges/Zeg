@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import ZegCore

@Test func transcribePsyValidationFailsClosedForMissingAssets() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(throws: TranscribePsyEngineError.missingModelAsset("Encoder.mlmodelc")) {
        try TranscribePsyEngine.validateAssets(in: directory, model: .multilingual)
    }
}

@Test func transcribePsyValidationAcceptsOnlyCompleteLocalAssetSet() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    for model in TranscriptionModel.allCases {
        for assetName in TranscribePsyEngine.requiredAssetNames(for: model) {
            let assetURL = directory.appendingPathComponent(assetName)
            if assetName.hasSuffix(".mlmodelc") {
                try FileManager.default.createDirectory(at: assetURL, withIntermediateDirectories: true)
            } else {
                try Data("{}".utf8).write(to: assetURL)
            }
        }
        try TranscribePsyEngine.validateAssets(in: directory, model: model)
    }
}

@Test func vocabularyLoaderRejectsEmptyOrMalformedData() throws {
    let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: fileURL) }

    try Data("{}".utf8).write(to: fileURL)
    #expect(throws: TranscribePsyEngineError.invalidVocabulary) {
        _ = try TranscribePsyEngine.loadVocabulary(from: fileURL)
    }

    try Data("not-json".utf8).write(to: fileURL)
    #expect(throws: TranscribePsyEngineError.invalidVocabulary) {
        _ = try TranscribePsyEngine.loadVocabulary(from: fileURL)
    }
}

@Test func vocabularyLoaderMapsNumericTokenIdentifiers() throws {
    let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: fileURL) }
    try Data(#"{"0":"<blank>","42":"▁home"}"#.utf8).write(to: fileURL)

    let vocabulary = try TranscribePsyEngine.loadVocabulary(from: fileURL)
    #expect(vocabulary[0] == "<blank>")
    #expect(vocabulary[42] == "▁home")
}

/// Opt-in end-to-end gate used by `scripts/model-smoke.sh` after the locked
/// model has been staged. Normal unit-test runs do not require the large model.
@Test func realModelSmokeTranscribesGeneratedSpeech() async throws {
    let environment = ProcessInfo.processInfo.environment
    guard environment["ZEG_MODEL_SMOKE"] == "1" else { return }

    let modelPath = try #require(environment["ZEG_MODEL_SMOKE_MODEL_DIR"])
    let audioPath = try #require(environment["ZEG_MODEL_SMOKE_AUDIO_FILE"])
    let audioFile = try AVAudioFile(forReading: URL(fileURLWithPath: audioPath))
    #expect(audioFile.length > 0)

    let frameCapacity = AVAudioFrameCount(audioFile.length)
    let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: audioFile.processingFormat, frameCapacity: frameCapacity)
    )
    try audioFile.read(into: buffer)
    let channel = try #require(buffer.floatChannelData?[0])
    let samples = Array(
        UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
    )
    #expect(!samples.isEmpty)

    let modelID = try #require(environment["ZEG_MODEL_SMOKE_MODEL_ID"])
    let model = try #require(TranscriptionModel(rawValue: modelID.split(separator: "/").last.map(String.init) ?? modelID))
    let engine = TranscribePsyEngine(
        modelDirectoryURL: URL(fileURLWithPath: modelPath),
        model: model
    )
    let transcript = try await engine.transcribe(
        CapturedAudio(samples: samples, sampleRate: audioFile.processingFormat.sampleRate),
        language: .automatic,
        model: model
    )
    #expect(!transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    // A fallback-only build can pass a final-transcription smoke test. Require
    // a real short-graph prediction as well, then exercise the full fallback.
    let deadline = ContinuousClock.now + .seconds(90)
    while !(await engine.isPreviewEncoderReady), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(100))
    }
    try #require(await engine.isPreviewEncoderReady)
    let rate = audioFile.processingFormat.sampleRate
    let clip = CapturedAudio(samples: Array(samples.prefix(Int(rate * 8))), sampleRate: rate)
    let short = try await engine.preview(clip, language: .automatic, model: model)
    #expect(!short.isEmpty)
    #expect(await engine.isPreviewEncoderReady)
    await engine.setPreviewEnabled(false)
    #expect(await !engine.isPreviewEncoderReady)
    let full = try await engine.preview(clip, language: .automatic, model: model)
    #expect(full == short)
    // The compact checkpoint used to invent a sentence on a quiet microphone.
    let silent = CapturedAudio(samples: .init(repeating: 0, count: 8 * 16_000), sampleRate: 16_000)
    #expect(try await engine.transcribe(silent, language: .automatic, model: model).isEmpty)
}

@Test func previewKeepsAnAgreedPhraseThroughOneContradiction() {
    var preview = PreviewConsensus()
    #expect(preview.update("Let's", startFrame: 0) == "Let's")
    #expect(preview.update("Let's meet.", startFrame: 0) == "Let's meet.")
    #expect(preview.update("Lods made by the", startFrame: 0) == nil)
    #expect(preview.update("Let's meet by the old", startFrame: 0) == "Let's meet by the old")
    #expect(preview.update("Let's meet by the oak", startFrame: 0) == "Let's meet by the oak")
    #expect(preview.update("We met by the oak", startFrame: 0) == nil)
    #expect(preview.update("We met by the oak", startFrame: 0) == "We met by the oak")
    #expect(preview.update("At the station", startFrame: 20_480) == "At the station")
}
