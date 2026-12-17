import AppKit
import SwiftUI

extension NSColor {
    // The dictation panel always uses a dark appearance.
    static let zegRecordingOnDark = NSColor(srgbRed: 0.984, green: 0.536, blue: 0.305, alpha: 1)
}

extension Color {
    static let zegGraphite = Color(red: 0.125, green: 0.126, blue: 0.119)
    static let zegWarmWhite = Color(red: 0.978, green: 0.969, blue: 0.946)

    // These are dynamic AppKit colors so the menu and Settings follow a
    // change of appearance without recreating their windows.
    static let zegInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.978, green: 0.969, blue: 0.946, alpha: 1)
            : NSColor(srgbRed: 0.125, green: 0.126, blue: 0.119, alpha: 1)
    })
    static let zegRecording = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .zegRecordingOnDark
            : NSColor(srgbRed: 0.718, green: 0.268, blue: 0.101, alpha: 1)
    })
}

extension View {
    // Let AppKit own the title bar and its hit testing. A background applied
    // just to the content view leaves a hole above it in a clear NSWindow.
    @ViewBuilder func zegWindowBackground() -> some View {
        if #available(macOS 26, *) {
            containerBackground(for: .window) { WindowGlass() }
        } else if #available(macOS 15, *) {
            containerBackground(.regularMaterial, for: .window)
        } else {
            background(.regularMaterial)
        }
    }

    @ViewBuilder func zegPrimaryAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent)
                .controlSize(.large)
                .tint(Color.zegRecording)
                .fontWeight(.semibold)
        } else {
            buttonStyle(ZegActionStyle())
        }
    }

    @ViewBuilder func zegSecondaryAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

@available(macOS 26, *)
private struct WindowGlass: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let paper: Color = dark ? .zegGraphite : .zegWarmWhite
        Group {
            if opaque || contrast == .increased {
                paper
            } else {
                paper.opacity(dark ? 0.26 : 0.39)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .ignoresSafeArea()
        // Glass does not provide an input region between controls on its
        // own. Without this background macOS sends the wheel to the app below.
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }
}

/// Only the borderless menu and floating panel use a clear backing.
struct ZegSurface: View {
    var material: NSVisualEffectView.Material = .popover
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var solid: Bool { opaque || contrast == .increased }
    private var paper: Color { scheme == .dark ? .zegGraphite : .zegWarmWhite }

    var body: some View {
        Group {
            if material == .hudWindow {
                bubble
            } else if solid {
                paper
            } else if #available(macOS 26, *) {
                paper.opacity(scheme == .dark ? 0.18 : 0.21)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                    .background(GlassWindowBacking())
            } else {
                Backdrop(material: material).overlay(paper.opacity(0.13))
            }
        }
        // The menu owns its gaps. Only the floating transcript should
        // leave hit testing to the controls and hover area above it.
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .allowsHitTesting(material != .hudWindow)
        .accessibilityHidden(true)
    }

    // The dictation panel already has a clear backing.
    private struct GlassWindowBacking: NSViewRepresentable {
        final class Backing: NSView {
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                guard let window, !window.styleMask.contains(.titled) else { return }
                window.isOpaque = false
                window.backgroundColor = .clear
            }
        }

        func makeNSView(context: Context) -> Backing { Backing() }
        func updateNSView(_ view: Backing, context: Context) {}
    }

    private var bubble: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Group {
            if solid {
                shape.fill(Color.zegGraphite)
            } else if #available(macOS 26, *) {
                // Clear glass keeps the colors behind the panel. Dim the
                // glass enough for white lettering over a white document.
                shape
                    .fill(LinearGradient(
                        colors: [.black.opacity(0.39), .black.opacity(0.50)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .glassEffect(.clear, in: shape)
            } else {
                Backdrop(material: .hudWindow)
                    .overlay(Color.black.opacity(0.26))
                    .clipShape(shape)
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.52), .white.opacity(0.10), .white.opacity(0.22)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 0.7
            )
        }
        .environment(\.colorScheme, .dark)
    }

    private struct Backdrop: NSViewRepresentable {
        let material: NSVisualEffectView.Material

        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            view.blendingMode = .behindWindow
            view.state = .active
            return view
        }

        func updateNSView(_ view: NSVisualEffectView, context: Context) {
            view.material = material
        }
    }
}

struct ZegWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            WaveformMark()
                .frame(width: 23, height: 22)
                .accessibilityHidden(true)
            Text("Zeg")
                .font(.system(size: 19, weight: .semibold))
                .tracking(-0.55)
        }
        .foregroundStyle(Color.zegInk)
    }
}

struct WaveformMark: Shape {
    // The top and center of the waveform Z. Rotate the first row for the
    // base so the silhouette is balanced at menu-bar size.
    private static let top: [(CGFloat, CGFloat)] = [
        (301, 34), (284, 68), (263, 110), (296, 44), (281, 74),
        (303, 30), (286, 46), (290, 126), (295, 49),
    ]
    private static let diagonal: [(CGFloat, CGFloat)] = [
        (573, 54), (526, 70), (463, 98), (428, 70), (397, 54),
    ]

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 544
        let width = 45 * unit
        var path = Path()
        func bar(_ column: Int, _ y: CGFloat, _ length: CGFloat) {
            let x = rect.midX + CGFloat(column - 4) * 62 * unit
            path.addRoundedRect(in: CGRect(x: x - width / 2, y: rect.midY + (y - 512) * unit - width / 2,
                                          width: width, height: length * unit + width),
                                cornerSize: CGSize(width: width / 2, height: width / 2))
        }
        for (i, sample) in Self.top.enumerated() {
            bar(i, sample.0, sample.1)
            bar(8 - i, 1024 - sample.0 - sample.1, sample.1)
        }
        for (i, sample) in Self.diagonal.enumerated() { bar(i + 2, sample.0, sample.1) }
        return path
    }

    @MainActor static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 19, height: 19), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(WaveformMark().path(in: rect).cgPath)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// A static illustration for the welcome screen. No audio or idle timer.
struct WelcomeWaveform: View {
    var body: some View {
        Canvas { context, size in
            let samples: [CGFloat] = [
                1, 1, 1, 2, 1, 3, 5, 3, 7, 9, 6, 12, 14, 9, 7, 6, 3, 1, 2, 4,
                8, 18, 24, 16, 31, 26, 19, 12, 9, 11, 6, 4, 2, 1, 1, 2, 2, 6, 4,
                10, 14, 19, 14, 28, 35, 29, 21, 33, 25, 16, 21, 18, 12, 8, 7, 3, 1,
                3, 7, 5, 12, 19, 14, 9, 11, 6, 3, 4, 2, 3, 1, 1, 1,
            ]
            let step = size.width / CGFloat(samples.count)
            for (index, level) in samples.enumerated() {
                let h = max(2.5, size.height * level / 35)
                let rect = CGRect(x: (CGFloat(index) + 0.5) * step - 1.25,
                                  y: (size.height - h) / 2, width: 2.5, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.25),
                             with: .color(.zegRecording.opacity(min(1, 0.24 + level / 27))))
            }
        }
        .accessibilityHidden(true)
    }
}

struct ZegActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 34)
            .foregroundStyle(scheme == .dark ? Color.zegGraphite : Color.zegWarmWhite)
            .background(Color.zegInk, in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.38)
    }
}

struct ZegSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(Rectangle())
                .onTapGesture {
                    if isEnabled { configuration.isOn.toggle() }
                }

            // macOS can gray out the native tint in an inactive menu.
            // Give only the track an orange backing and keep the system thumb.
            Toggle(configuration)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color.zegRecording)
                .background {
                    if configuration.isOn {
                        Capsule()
                            .fill(Color.zegRecording)
                            .opacity(isEnabled ? 1 : 0.4)
                    }
                }
        }
        .accessibilityRepresentation {
            Toggle(configuration).toggleStyle(.switch)
        }
    }
}

struct ShortcutKeys: View {
    let descriptor: HotkeyDescriptor
    var large = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let modifiers = HotkeyDescriptor.modifierDisplay(descriptor.modifiers).map(String.init)
        HStack(spacing: large ? 5 : 3) {
            ForEach(modifiers + [HotkeyDescriptor.keyDisplay(descriptor.keyCode)], id: \.self) { key in
                Text(key)
                    .font(.system(size: large ? (key.count > 1 ? 15 : 19) : 13, weight: .medium))
                    .padding(.horizontal, key.count > 1 ? (large ? 15 : 7) : 3)
                    .frame(minWidth: large ? 36 : 24, minHeight: large ? 36 : 24)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: large ? 8 : 5, style: .continuous)
                        if #available(macOS 26, *) {
                            Color.clear.glassEffect(.regular, in: shape)
                        } else {
                            shape.fill(scheme == .dark ? .white.opacity(0.10) : .white.opacity(0.76))
                                .shadow(color: .black.opacity(0.12), radius: 0.6, y: 1)
                                .overlay(shape.strokeBorder(Color.zegInk.opacity(0.14), lineWidth: 0.7))
                        }
                    }
            }
        }
        .foregroundStyle(Color.zegInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(descriptor.displayName)
    }
}
