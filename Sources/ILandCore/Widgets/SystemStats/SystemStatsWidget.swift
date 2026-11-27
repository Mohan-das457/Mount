import SwiftUI

@MainActor
public final class SystemStatsWidget: NotchWidgetDefinition {
    public let id: WidgetID = "system-stats"
    public let metadata = WidgetMetadata(
        id: "system-stats",
        title: "System Stats",
        shortTitle: "Stats",
        systemImage: "cpu",
        accentColorName: .blue,
        category: .awareness,
        summary: "Live CPU load, memory pressure, thermal state, and network speed."
    )

    public let store: SystemStatsStore

    public init(store: SystemStatsStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        store.compactBadge
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        SystemStatsView(store: store)
    }
}

private struct SystemStatsView: View {
    let store: SystemStatsStore

    var body: some View {
        let s = store.snapshot
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(s.thermal.tone.color)
                        .frame(width: 6, height: 6)
                    Text("Thermal: \(s.thermal.rawValue)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                }

                Spacer()

                Button {
                    store.pinBadgeToNotch.toggle()
                } label: {
                    Label(
                        store.pinBadgeToNotch ? "In Notch Ear" : "Pin % to Notch",
                        systemImage: store.pinBadgeToNotch ? "eye.fill" : "eye"
                    )
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(store.pinBadgeToNotch ? AccentTone.blue.color : .white.opacity(0.62))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        store.pinBadgeToNotch ? AccentTone.blue.color.opacity(0.16) : Color.white.opacity(0.07),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                gaugeCard(
                    icon: "cpu",
                    title: "CPU Load",
                    value: String(format: "%.0f%%", s.cpuPercent),
                    subtitle: s.cpuPercent >= 70 ? "Heavy build" : "Normal",
                    fraction: s.cpuPercent / 100.0,
                    tone: s.cpuPercent >= 75 ? .coral : .blue
                )

                gaugeCard(
                    icon: "memorychip",
                    title: "Memory",
                    value: "\(s.memoryPercent)%",
                    subtitle: s.formattedMemorySummary,
                    fraction: s.memoryFraction,
                    tone: s.memoryPercent >= 85 ? .amber : .emerald
                )
            }

            HStack(spacing: 12) {
                networkPill(
                    icon: "arrow.down.circle.fill",
                    label: "Download",
                    rate: SystemStatsSnapshot.formatRate(s.downloadBytesPerSec),
                    color: AccentTone.emerald.color
                )

                networkPill(
                    icon: "arrow.up.circle.fill",
                    label: "Upload",
                    rate: SystemStatsSnapshot.formatRate(s.uploadBytesPerSec),
                    color: AccentTone.violet.color
                )
            }
        }
        .onAppear {
            store.refresh()
        }
    }

    private func gaugeCard(
        icon: String,
        title: String,
        value: String,
        subtitle: String,
        fraction: Double,
        tone: AccentTone
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tone.color)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text(value)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(tone.color)
                        .frame(width: max(4, geo.size.width * max(0, min(1, fraction))))
                }
            }
            .frame(height: 5)

            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func networkPill(icon: String, label: String, rate: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                Text(rate)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.92))
            }
            Spacer()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
