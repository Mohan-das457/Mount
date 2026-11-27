import AppKit
import SwiftUI

@MainActor
public final class MicCameraWidget: NotchWidgetDefinition {
    public let id: WidgetID = "mic-camera"
    public let metadata = WidgetMetadata(
        id: "mic-camera",
        title: "Mic & Camera",
        shortTitle: "Mic/Cam",
        systemImage: "mic.fill",
        accentColorName: .emerald,
        category: .awareness,
        summary: "Live microphone and camera hardware activity monitor."
    )

    public let store: MicCameraStore

    public init(store: MicCameraStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        store.compactBadge
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        MicCameraView(store: store)
    }
}

private struct MicCameraView: View {
    let store: MicCameraStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                statusCard(
                    title: "Microphone",
                    isActive: store.snapshot.isMicActive,
                    activeTone: .amber,
                    systemImage: store.snapshot.isDefaultInputMuted == true ? "mic.slash.fill" : "mic.fill",
                    subtitle: micSubtitle
                ) {
                    if store.snapshot.canToggleDefaultInputMute {
                        Button(store.snapshot.isDefaultInputMuted == true ? "Unmute" : "Mute") {
                            store.toggleMuteDefaultInput()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            store.snapshot.isDefaultInputMuted == true
                                ? AccentTone.coral.color
                                : Color.white.opacity(0.85),
                            in: Capsule()
                        )
                    }
                }

                statusCard(
                    title: "Camera",
                    isActive: store.snapshot.isCameraActive,
                    activeTone: .emerald,
                    systemImage: store.snapshot.isCameraActive ? "video.fill" : "video.slash",
                    subtitle: cameraSubtitle
                ) {
                    Button("Privacy") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Recent Hardware Events")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))

                if store.history.isEmpty {
                    Text("No mic or camera transitions recorded in this session yet.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.38))
                        .padding(.vertical, 4)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(store.history.prefix(4)) { entry in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(entry.isActive ? (entry.kind == .camera ? AccentTone.emerald.color : AccentTone.amber.color) : Color.white.opacity(0.25))
                                        .frame(width: 6, height: 6)
                                    Text(entry.message)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.85))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(entry.timestamp, style: .time)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.4))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var micSubtitle: String {
        if let active = store.snapshot.activeMicrophones.first {
            return "In use • \(active.name)"
        }
        if store.snapshot.isDefaultInputMuted == true {
            return "Muted • \(store.snapshot.defaultInputDeviceName ?? "Default Input")"
        }
        return "Idle • \(store.snapshot.defaultInputDeviceName ?? "\(store.snapshot.microphones.count) input(s)")"
    }

    private var cameraSubtitle: String {
        if let active = store.snapshot.activeCameras.first {
            return "In use • \(active.name)"
        }
        return "Idle • \(store.snapshot.cameras.first?.name ?? "\(store.snapshot.cameras.count) camera(s)")"
    }

    private func statusCard<Accessory: View>(
        title: String,
        isActive: Bool,
        activeTone: AccentTone,
        systemImage: String,
        subtitle: String,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isActive ? activeTone.color : Color.white.opacity(0.2))
                        .frame(width: 7, height: 7)
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isActive ? activeTone.color : .white.opacity(0.65))
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Spacer()
                accessory()
            }

            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(isActive ? 0.9 : 0.5))
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (isActive ? activeTone.color.opacity(0.12) : Color.white.opacity(0.05)),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isActive ? activeTone.color.opacity(0.35) : Color.clear, lineWidth: 1)
        )
    }
}
