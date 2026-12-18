import AVFoundation
import Observation
import SwiftUI

/// The choice belongs to the user in Control Center. Opening Settings must
/// not start audio capture, change the route or claim isolation is active.
struct MicrophoneModeControl: View {
    let recording: Bool
    @State private var mode = MicrophoneModes()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Text("Mic Mode")
                Spacer()
                Text(mode.preferred).foregroundStyle(.secondary)
                Button("Choose in macOS…") {
                    AVCaptureDevice.showSystemUserInterface(.microphoneModes)
                }
                .zegSecondaryAction()
                .accessibilityLabel("Choose Mic Mode in macOS")
            }
            if recording {
                Text("In use now · \(mode.active)")
                    .foregroundStyle(mode.preferred == mode.active ? Color.secondary : Color.zegRecording)
                    .font(.callout.weight(.medium))
            }
            Text("Voice Isolation reduces background noise. If Mic Mode is unavailable, click the orange microphone in the macOS menu bar while dictating. Options depend on your microphone.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .onAppear { mode.start() }
        .onDisappear { mode.stop() }
    }
}

@MainActor
@Observable
private final class MicrophoneModes: NSObject {
    private(set) var preferred = title(AVCaptureDevice.preferredMicrophoneMode)
    private(set) var active = title(AVCaptureDevice.activeMicrophoneMode)
    @ObservationIgnored private var observing = false

    private static func title(_ value: AVCaptureDevice.MicrophoneMode) -> String {
        switch value {
        case .voiceIsolation: "Voice Isolation"
        case .standard: "Standard"
        case .wideSpectrum: "Wide Spectrum"
        @unknown default: "System selection"
        }
    }

    func start() {
        guard !observing else { return }
        observing = true
        AVCaptureDevice.addObserver(self, forKeyPath: #keyPath(AVCaptureDevice.preferredMicrophoneMode),
                                    options: [.initial, .new], context: nil)
        AVCaptureDevice.addObserver(self, forKeyPath: #keyPath(AVCaptureDevice.activeMicrophoneMode),
                                    options: [.new], context: nil)
    }

    func stop() {
        guard observing else { return }
        observing = false
        AVCaptureDevice.removeObserver(self, forKeyPath: #keyPath(AVCaptureDevice.preferredMicrophoneMode))
        AVCaptureDevice.removeObserver(self, forKeyPath: #keyPath(AVCaptureDevice.activeMicrophoneMode))
    }

    isolated deinit { stop() }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        Task { @MainActor [weak self] in
            self?.preferred = Self.title(AVCaptureDevice.preferredMicrophoneMode)
            self?.active = Self.title(AVCaptureDevice.activeMicrophoneMode)
        }
    }
}
