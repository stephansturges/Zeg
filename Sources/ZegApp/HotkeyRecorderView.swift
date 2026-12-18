import AppKit
import SwiftUI

struct HotkeyRecorderView: View {
    let hotkey: HotkeyDescriptor
    let instructions: String
    let onChange: (HotkeyDescriptor) -> Void
    let editingChanged: (Bool) -> Void
    var featured = false

    @State private var isRecording = false
    @State private var eventMonitor: Any?
    @State private var validationMessage: String?
    @State private var hovered = false

    var body: some View {
        VStack(alignment: featured ? .center : .leading, spacing: 7) {
            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                HStack(spacing: 9) {
                    if isRecording {
                        Text("Press a shortcut…")
                            .fontWeight(.medium)
                        Text("Cancel")
                            .foregroundStyle(.secondary)
                    } else {
                        ShortcutKeys(descriptor: hotkey, large: featured)
                            .overlay(alignment: .trailing) {
                                if featured && hovered {
                                    Image(systemName: "pencil")
                                        .foregroundStyle(.secondary)
                                        .offset(x: 22)
                                }
                            }
                        if !featured {
                            Spacer(minLength: 10)
                            Text("Change")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: featured ? 38 : 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isRecording ? "Cancel shortcut recording" : "Change the dictation shortcut")
            .accessibilityLabel(isRecording ? "Cancel shortcut recording" : "Change dictation shortcut")
            .accessibilityValue(hotkey.displayName)
            .onHover { hovered = $0 }

            if validationMessage != nil || !instructions.isEmpty {
                Text(validationMessage ?? instructions)
                    .font(.callout)
                    .foregroundStyle(validationMessage == nil ? Color.secondary : Color.red)
                    .multilineTextAlignment(featured ? .center : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear(perform: stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if isRecording { stopRecording() }
        }
        .onChange(of: hotkey) { _, _ in stopRecording() }
        .onChange(of: isRecording) { _, active in
            if !active { validationMessage = nil }
        }
    }

    private func startRecording() {
        stopRecording()
        validationMessage = nil
        isRecording = true
        editingChanged(true)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .flagsChanged {
                guard event.keyCode == HotkeyDescriptor.fn.keyCode, event.modifierFlags.contains(.function),
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
                else { return event }
                onChange(.fn)
                stopRecording()
                return nil
            }
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }

            let descriptor = HotkeyDescriptor(
                keyCode: event.keyCode,
                modifierRawValue: event.modifierFlags
                    .intersection(.deviceIndependentFlagsMask)
                    .rawValue
            )
            guard descriptor.isSuitableGlobalShortcut else {
                validationMessage = "Use Fn, F13–F20, or a shortcut with Control, Option or Command."
                NSSound.beep()
                return nil
            }

            onChange(descriptor)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if isRecording { editingChanged(false) }
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        isRecording = false
    }
}
