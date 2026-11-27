import SwiftUI

@MainActor
public final class BatteryWidget: NotchWidgetDefinition {
    public let id: WidgetID = "battery-status"
    public let metadata = WidgetMetadata(
        id: "battery-status",
        title: "Battery",
        shortTitle: "Battery",
        systemImage: "battery.100percent.bolt",
        accentColorName: .emerald,
        category: .awareness,
        summary: "Charging animation, remaining time estimate, and low-battery warnings."
    )

    public let store: BatteryStore

    public init(store: BatteryStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        store.compactBadge
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        BatteryStatusView(store: store)
    }
}

private struct BatteryStatusView: View {
    let store: BatteryStore

    var body: some View {
        let s = store.snapshot
        let tone: AccentTone = s.isLowBattery ? .coral : (s.isCharging || s.powerSource != .battery ? .emerald : .blue)

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 14) {
                batteryVisual(snapshot: s, tone: tone)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(s.hasBattery ? "\(s.percentage)%" : "AC")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)

                        if s.isCharging {
                            Label("Charging", systemImage: "bolt.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(AccentTone.emerald.color, in: Capsule())
                        } else if s.isLowBattery {
                            Label("Low Battery", systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(AccentTone.coral.color, in: Capsule())
                        }
                    }

                    Text(s.statusDescription)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }

                Spacer()
            }

            // Progress fill strip
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            LinearGradient(
                                colors: [tone.color.opacity(0.85), tone.color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * CGFloat(s.percentage) / 100.0))
                }
            }
            .frame(height: 10)

            HStack(spacing: 8) {
                infoTag(
                    icon: s.powerSource == .battery ? "battery.75percent" : "powerplug.fill",
                    label: s.powerSource == .battery ? "Source: Battery" : "Source: Power Adapter"
                )

                infoTag(
                    icon: s.isLowPowerMode ? "leaf.fill" : "bolt.horizontal.fill",
                    label: s.isLowPowerMode ? "Low Power Mode: On" : "Low Power Mode: Off",
                    tint: s.isLowPowerMode ? AccentTone.amber.color : .white.opacity(0.55)
                )
            }
        }
        .onAppear {
            store.refresh()
        }
    }

    @ViewBuilder
    private func batteryVisual(snapshot: BatterySnapshot, tone: AccentTone) -> some View {
        if snapshot.isCharging {
            TimelineView(.periodic(from: .now, by: 0.6)) { timeline in
                let step = Int(timeline.date.timeIntervalSinceReferenceDate / 0.6) % 2
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tone.color.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(tone.color)
                        .scaleEffect(step == 0 ? 1.0 : 1.14)
                        .animation(.easeInOut(duration: 0.45), value: step)
                }
            }
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tone.color.opacity(0.14))
                    .frame(width: 52, height: 52)
                Image(systemName: snapshot.hasBattery ? "battery.100percent" : "powerplug.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tone.color)
            }
        }
    }

    private func infoTag(icon: String, label: String, tint: Color = .white.opacity(0.55)) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
