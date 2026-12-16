import CoreAudio
import SwiftUI
import ZegCore

/// Show the physical input even when the setting follows macOS. An explicit
/// choice of the same device remains pinned when a headset is connected.
struct MicrophonePicker: View {
    let model: ZegFrontendModel
    var inline = false

    private var selected: AudioInputDevice? {
        if let uid = model.settings.inputDeviceUID {
            return model.availableMicrophones.first { $0.uid == uid }
        }
        return model.availableMicrophones.first(where: \.isSystemDefault)
    }

    private var defaultTitle: String {
        guard let device = model.availableMicrophones.first(where: \.isSystemDefault) else {
            return "System Default"
        }
        return "System Default · \(device.name)"
    }

    private var selection: Binding<String> {
        Binding(
            get: { model.settings.inputDeviceUID ?? "" },
            set: { model.setInputDevice(uid: $0.isEmpty ? nil : $0) }
        )
    }

    private var choices: some View {
        Picker("Microphone", selection: selection) {
            Text(defaultTitle).tag("")
            if let uid = model.settings.inputDeviceUID, selected == nil {
                Text("Selected input unavailable").tag(uid).disabled(true)
            }
            ForEach(model.availableMicrophones) { device in
                Text(device.name).tag(device.uid)
            }
        }
    }

    var body: some View {
        Group {
            if inline {
                let name = selected?.name ?? "Input unavailable"
                Menu {
                    choices.pickerStyle(.inline)
                    Divider()
                    Button("Refresh Microphones") { Task { await model.refreshMicrophones() } }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mic")
                            .frame(width: 19)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(model.settings.inputDeviceUID == nil ? "System Default" : "Selected microphone")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 4)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .help("Choose the microphone. Current input is \(name).")
                .accessibilityLabel("Microphone")
                .accessibilityValue(model.settings.inputDeviceUID == nil ? defaultTitle : name)
            } else {
                choices
            }
        }
        .disabled(model.controller.state.isBusy)
        .task { await watchInputs() }
    }

    // Sign up only for changes to the device list or default input. A
    // notification enumerates devices without touching the microphone or
    // changing a saved preference while a headset is reconnecting.
    private func watchInputs() async {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]
        let (events, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let listener: AudioObjectPropertyListenerBlock = { _, _ in continuation.yield(()) }
        var addresses = selectors.map {
            AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal,
                                       mElement: kAudioObjectPropertyElementMain)
        }
        for i in addresses.indices {
            AudioObjectAddPropertyListenerBlock(system, &addresses[i], .main, listener)
        }
        defer {
            for i in addresses.indices {
                AudioObjectRemovePropertyListenerBlock(system, &addresses[i], .main, listener)
            }
            continuation.finish()
        }
        continuation.yield(())
        for await _ in events {
            await model.refreshMicrophones(resetMissingSelection: false)
        }
    }
}
