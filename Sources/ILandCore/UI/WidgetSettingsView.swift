import SwiftUI

/// Settings panel to toggle widgets on/off, reorder them, and adjust notch RGB/hover behavior.
public struct WidgetSettingsView: View {
    public let registry: WidgetRegistry
    public let settings: NotchSettingsStore?

    public init(registry: WidgetRegistry, settings: NotchSettingsStore? = nil) {
        self.registry = registry
        self.settings = settings
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let settings {
                    behaviorSection(settings: settings)
                }

                HStack {
                    Text("Widgets & Order")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Text("Scroll top bar or press ⌘[ / ⌘] to switch")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }

                VStack(spacing: 6) {
                    let widgets = registry.orderedAllWidgets
                    ForEach(Array(widgets.enumerated()), id: \.element.id) { index, widget in
                        widgetRow(widget: widget, index: index, total: widgets.count)
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func behaviorSection(settings: NotchSettingsStore) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notch Effects & Behavior")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))

            HStack(spacing: 10) {
                settingToggleRow(
                    icon: "sparkles",
                    color: AccentTone.violet.color,
                    title: "RGB Light on Alerts & Calls",
                    isOn: Binding(
                        get: { settings.rgbGlowEnabled },
                        set: { settings.rgbGlowEnabled = $0 }
                    )
                )

                settingToggleRow(
                    icon: "cursorarrow.motionlines",
                    color: AccentTone.blue.color,
                    title: "Hover to Expand",
                    isOn: Binding(
                        get: { settings.expandOnHover },
                        set: { settings.expandOnHover = $0 }
                    )
                )
            }
        }
    }

    private func settingToggleRow(icon: String, color: Color, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func widgetRow(widget: AnyNotchWidget, index: Int, total: Int) -> some View {
        let isEnabled = registry.enabledWidgets.contains(where: { $0.id == widget.id })

        return HStack(spacing: 10) {
            Image(systemName: widget.metadata.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(widget.metadata.accentColorName.color)
                .frame(width: 24, height: 24)
                .background(widget.metadata.accentColorName.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                Text(widget.metadata.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(isEnabled ? 0.92 : 0.45))
                Text(widget.metadata.summary)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        registry.moveWidget(id: widget.id, offset: -1)
                    }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(index > 0 ? 0.7 : 0.2))
                .disabled(index == 0)

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        registry.moveWidget(id: widget.id, offset: 1)
                    }
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(index < total - 1 ? 0.7 : 0.2))
                .disabled(index == total - 1)
            }

            Toggle("", isOn: Binding(
                get: { isEnabled },
                set: { newValue in
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        registry.setEnabled(newValue, for: widget.id)
                    }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
