import Foundation

public struct AudioInputDevice: Identifiable, Equatable, Sendable {
    public let uid: String
    public let name: String
    public let isSystemDefault: Bool

    public init(uid: String, name: String, isSystemDefault: Bool = false) {
        self.uid = uid
        self.name = name
        self.isSystemDefault = isSystemDefault
    }

    public var id: String { uid }
}

public struct CapturedAudio: Equatable, Sendable {
    public let samples: [Float]
    public let sampleRate: Double

    // A rolling preview can be shorter than the window limit even after
    // it has left the start of the recording. Only origin-aligned audio
    // can extend the predictor prefix reused for the final transcription.
    let startFrame: Int
    var startsAtOrigin: Bool { startFrame == 0 }

    public init(samples: [Float], sampleRate: Double) {
        self.init(samples: samples, sampleRate: sampleRate, startFrame: 0)
    }

    init(samples: [Float], sampleRate: Double, startFrame: Int) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.startFrame = startFrame
    }

    public var duration: TimeInterval {
        guard sampleRate > 0 else { return 0 }
        return Double(samples.count) / sampleRate
    }
}

/// Whether an external, memory-only audio source was accepted for local
/// transcription. External sources include a future directly paired BLE audio
/// accessory; they never need to impersonate the Mac microphone.
public enum ExternalAudioSubmissionResult: Equatable, Sendable {
    case accepted
    case busy
    case invalidAudio
}

public enum DictationSessionState: Equatable, Sendable {
    case idle
    case preparing
    case recording
    case transcribing
    case cleaning(CleanupFormat)
    case inserting
    case failed(DictationFailure)

    public var isBusy: Bool {
        switch self {
        case .preparing, .recording, .transcribing, .cleaning, .inserting: true
        case .idle, .failed: false
        }
    }
}

/// Content-free status for the panel and accessibility announcements.
public enum DictationProgress: Equatable, Sendable {
    case finalizing
    case cleaning(CleanupFormat)
    case fallingBack(CleanupFormat, CleanupFallbackReason)
    case formattedTextReady(PendingInsertionReason)
}

/// Only the status crosses into the overlay. The controller owns the
/// full transcripts until the result is dismissed or replaced.
public enum SmartResultNotice: Equatable, Sendable {
    case draft(warning: String?)
    case originalOnly(String)
}

/// Display state only. The copyable value stays in the controller, even when
/// the user has chosen to keep all transcript text off screen.
public enum DictationOverlay: Equatable, Sendable {
    case starting
    case listening
    case preview(String)
    case progress(DictationProgress)
    case inserting
    case rewriting
    case finished(text: String?, issue: PendingInsertionReason?, smart: SmartResultNotice? = nil)
}

/// One monotonic clock drives both the visible countdown and removal of
/// the copyable text. A hovered result has no deadline.
public struct ResultCountdown: Equatable, Sendable {
    public let fadeStarts: ContinuousClock.Instant
    public let expires: ContinuousClock.Instant

    public init(delay: Duration, fade: Duration = .seconds(3)) {
        fadeStarts = .now + delay
        expires = fadeStarts + fade
    }
}

public enum DictationFailure: String, Error, Equatable, Sendable {
    case microphonePermissionDenied
    case microphoneUnavailable
    case modelUnavailable
    case recordingFailed
    case noAudioCaptured
    case transcriptionFailed
    case accessibilityPermissionRequired
    case insertionFailed
    case insertionUncertain
    case recoveryRequired
}

extension DictationFailure: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied:
            "Microphone access is required to dictate."
        case .microphoneUnavailable:
            "The selected microphone is unavailable."
        case .modelUnavailable:
            "The bundled local transcription model is unavailable."
        case .recordingFailed:
            "Zeg could not record audio."
        case .noAudioCaptured:
            "No speech was captured."
        case .transcriptionFailed:
            "Local transcription failed."
        case .accessibilityPermissionRequired:
            "Accessibility access is required to type into other apps."
        case .insertionFailed:
            "Zeg could not type the transcript into the active app."
        case .insertionUncertain:
            "Zeg could not confirm the transcript reached the app. Retry or discard it."
        case .recoveryRequired:
            "Resolve an earlier transcript before starting another dictation."
        }
    }
}

public enum OnboardingRequirement: Equatable, Sendable {
    case microphone
    case accessibility
}

public enum GlobalHotkeyPhase: Equatable, Sendable {
    /// One physical key-down in press-to-start, press-to-submit mode.
    case toggle
    /// A hold gesture from the keyboard or a pointer button.
    case pressed
    case released
}

public enum TextInsertionMethod: Equatable, Sendable {
    case accessibility
    case unicodeEvents
    case clipboard
}

public enum AudioCaptureError: Error, Equatable, Sendable {
    case microphonePermissionDenied
    case microphoneUnavailable
    case invalidInputFormat
    case alreadyRecording
    case notRecording
    case engineStartFailed
    case noAudioCaptured
}

public enum AudioInputSelection: Equatable, Sendable {
    case systemDefault
    case requestedDevice
    case fellBackToSystemDefault
}

public enum TranscribePsyEngineError: Error, Equatable, Sendable {
    case unsupportedArchitecture
    case missingModelAsset(String)
    case invalidVocabulary
    case modelLoadFailed
    case emptyAudio
    case transcriptionFailed
}

public enum TextInsertionError: Error, Equatable, Sendable {
    case accessibilityPermissionRequired
    case unicodeEventCreationFailed
    case clipboardFallbackDisabled
    case clipboardSnapshotFailed
    case clipboardWriteFailed
    case pasteEventCreationFailed
    case destinationChanged
    case insertionFailed
    case insertionUncertain
    case multilineClipboardFallbackDisabled
    case blockedMultilineDestination
}
