import SwiftUI

@MainActor
public final class FocusTimerWidget: NotchWidgetDefinition {
    public let id: WidgetID = "focus-timer"
    public let metadata = WidgetMetadata(
        id: "focus-timer",
        title: "Focus Timer",
        shortTitle: "Focus",
        systemImage: "timer",
        accentColorName: .coral,
        category: .focusAndHabits,
        summary: "Pomodoro & deep work timer with ambient notch countdown."
    )

    public let store: FocusTimerStore

    public init(store: FocusTimerStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        guard store.hasModifiedTime else { return nil }
        return CompactStatusBadge(
            text: store.formattedRemaining,
            systemImage: store.isRunning ? "timer" : "pause.fill",
            tone: store.selectedPreset.isBreak ? .emerald : .coral
        )
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        FocusTimerView(store: store, context: context)
    }
}

private struct FocusTimerView: View {
    @Bindable var store: FocusTimerStore
    let context: WidgetContext

    @FocusState private var isTitleFocused: Bool

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.1), lineWidth: 7)

                Circle()
                    .trim(from: 0, to: store.progress)
                    .stroke(
                        store.selectedPreset.isBreak ? AccentTone.emerald.color : AccentTone.coral.color,
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: store.progress)

                VStack(spacing: 2) {
                    Text(store.formattedRemaining)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(store.isRunning ? "Running" : (store.remainingSeconds == 0 ? "Done" : "Paused"))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: 108, height: 108)

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    TextField("Session goal…", text: $store.sessionTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .focused($isTitleFocused)
                        .onTapGesture {
                            context.requestFocusKeyWindow()
                            isTitleFocused = true
                        }

                    Spacer()

                    Label("\(store.completedSessionsToday)", systemImage: "flame.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(AccentTone.amber.color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(AccentTone.amber.color.opacity(0.14), in: Capsule())
                        .help("Completed focus sessions today")
                }

                HStack(spacing: 5) {
                    ForEach(FocusPreset.allCases) { preset in
                        let isSelected = store.selectedPreset == preset
                        Button(preset.label) {
                            store.selectPreset(preset)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.75))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            isSelected
                                ? (preset.isBreak ? AccentTone.emerald.color : AccentTone.coral.color)
                                : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        store.toggleStartPause()
                    } label: {
                        Label(
                            store.isRunning ? "Pause" : (store.remainingSeconds == 0 ? "Restart" : "Start"),
                            systemImage: store.isRunning ? "pause.fill" : "play.fill"
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            store.selectedPreset.isBreak ? AccentTone.emerald.color : AccentTone.coral.color,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.reset()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
