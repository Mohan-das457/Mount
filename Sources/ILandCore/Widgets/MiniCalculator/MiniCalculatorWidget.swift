import AppKit
import Observation
import SwiftUI

@MainActor
public final class MiniCalculatorWidget: NotchWidgetDefinition {
    public let id: WidgetID = "mini-calculator"
    public let metadata = WidgetMetadata(
        id: "mini-calculator",
        title: "Calculator",
        shortTitle: "Calc",
        systemImage: "function",
        accentColorName: .amber,
        category: .quickActions,
        summary: "Instant math and unit converter (5kg to lb, 18% of 2400)."
    )

    public let store: MiniCalculatorStore

    public init(store: MiniCalculatorStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        nil
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        MiniCalculatorView(store: store, context: context)
    }
}

private struct MiniCalculatorView: View {
    @Bindable var store: MiniCalculatorStore
    let context: WidgetContext
    @FocusState private var isInputFocused: Bool

    private let examples = ["5kg to lb", "18% of 2400", "100c to f", "2gb to mb"]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "function")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AccentTone.amber.color)

                    TextField("Try: 5kg to lb, 18% of 2400, (12+8)*3…", text: $store.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(.white)
                        .focused($isInputFocused)
                        .onSubmit {
                            copyCurrentResult()
                            store.commitCurrentResult()
                        }
                        .onTapGesture {
                            context.requestFocusKeyWindow()
                            isInputFocused = true
                        }

                    if !store.query.isEmpty {
                        Button {
                            store.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
            }

            if let result = store.liveResult {
                HStack(spacing: 10) {
                    Text(result.categoryLabel.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(AccentTone.amber.color, in: Capsule())

                    Text("= \(result.formattedValue)")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer()

                    Button {
                        copyCurrentResult()
                        store.commitCurrentResult()
                    } label: {
                        Label(store.didCopyBanner ? "Copied" : "Copy", systemImage: store.didCopyBanner ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(store.didCopyBanner ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                store.didCopyBanner ? AccentTone.emerald.color : Color.white.opacity(0.1),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AccentTone.amber.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AccentTone.amber.color.opacity(0.25), lineWidth: 1)
                )
            } else {
                HStack(spacing: 6) {
                    ForEach(examples, id: \.self) { ex in
                        Button(ex) {
                            store.query = ex
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.07), in: Capsule())
                    }
                }
            }

            if !store.history.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.history) { item in
                            Button {
                                store.query = item.expression
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item.expression)
                                        .foregroundStyle(.white.opacity(0.55))
                                    Text("= \(item.formattedValue)")
                                        .foregroundStyle(.white.opacity(0.9))
                                        .fontWeight(.semibold)
                                }
                                .font(.system(size: 10, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if store.liveResult == nil {
                Text("Supports +, -, *, /, ^, %, parentheses, percentages, and units (mass, length, temp, data, time, speed, volume).")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }

            Spacer(minLength: 0)
        }
    }

    private func copyCurrentResult() {
        guard let result = store.liveResult else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.formattedValue, forType: .string)
        store.didCopyBanner = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            store.didCopyBanner = false
        }
    }
}
