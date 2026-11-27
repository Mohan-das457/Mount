import SwiftUI

/// Modular horizontal widget switcher rail and animated widget viewport.
/// Adding a new widget to `WidgetRegistry` automatically adds it here with
/// live status badges, directional slide transitions, and keyboard/scroll navigation.
public struct WidgetSwitcherView: View {
    public let registry: WidgetRegistry
    public let settings: NotchSettingsStore?
    public let launchAtLogin: LaunchAtLoginController?
    public let widgetContext: WidgetContext
    @Binding public var isShowingSettings: Bool
    @Binding public var isPinned: Bool
    public let onCollapse: () -> Void

    @Namespace private var switcherNamespace

    public init(
        registry: WidgetRegistry,
        settings: NotchSettingsStore? = nil,
        launchAtLogin: LaunchAtLoginController? = nil,
        widgetContext: WidgetContext,
        isShowingSettings: Binding<Bool>,
        isPinned: Binding<Bool>,
        onCollapse: @escaping () -> Void
    ) {
        self.registry = registry
        self.settings = settings
        self.launchAtLogin = launchAtLogin
        self.widgetContext = widgetContext
        self._isShowingSettings = isShowingSettings
        self._isPinned = isPinned
        self.onCollapse = onCollapse
    }

    public var body: some View {
        VStack(spacing: 10) {
            switcherBar

            Divider()
                .background(Color.white.opacity(0.08))

            activeContentArea
        }
    }

    private var switcherBar: some View {
        HStack(spacing: 6) {
            if !isShowingSettings {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        registry.selectPrevious()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 22, height: 24)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Previous Widget (⌘[)")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(registry.enabledWidgets) { widget in
                            switcherTab(for: widget)
                                .id(widget.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: registry.activeWidgetID) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }

            if !isShowingSettings {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        registry.selectNext()
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 22, height: 24)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Next Widget (⌘])")
            }

            controlButtons
        }
    }

    private func switcherTab(for widget: AnyNotchWidget) -> some View {
        let isSelected = !isShowingSettings && registry.activeWidget?.id == widget.id
        let badge = widget.compactBadge

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                isShowingSettings = false
                registry.select(widget.id)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: widget.metadata.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? widget.metadata.accentColorName.color : .white.opacity(0.7))

                Text(widget.metadata.shortTitle)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                    .lineLimit(1)

                if let badge {
                    Circle()
                        .fill(badge.tone.color)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(widget.metadata.accentColorName.color.opacity(0.35), lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "ActiveWidgetTab", in: switcherNamespace)
                }
            }
        }
        .buttonStyle(.plain)
        .help(widget.metadata.summary)
    }

    private var controlButtons: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isPinned.toggle()
                }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isPinned ? AccentTone.amber.color : .white.opacity(0.62))
                    .frame(width: 24, height: 24)
                    .background(
                        (isPinned ? AccentTone.amber.color.opacity(0.16) : Color.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 7)
                    )
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin Notch" : "Pin Notch Open")

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    isShowingSettings.toggle()
                }
            } label: {
                Image(systemName: isShowingSettings ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isShowingSettings ? .white : .white.opacity(0.65))
                    .frame(width: 24, height: 24)
                    .background(
                        (isShowingSettings ? Color.white.opacity(0.16) : Color.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 7)
                    )
            }
            .buttonStyle(.plain)
            .help(isShowingSettings ? "Back to Widgets" : "Configure Widgets")

            Button(action: onCollapse) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 22, height: 24)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .help("Collapse Notch (Esc)")
        }
    }

    @ViewBuilder
    private var activeContentArea: some View {
        if isShowingSettings {
            WidgetSettingsView(registry: registry, settings: settings, launchAtLogin: launchAtLogin)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else if let activeWidget = registry.activeWidget {
            let transition: AnyTransition = registry.lastSwitchDirection == .forward
                ? .asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                )
                : .asymmetric(
                    insertion: .move(edge: .leading).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                )

            activeWidget.makeExpandedView(context: widgetContext)
                .id(activeWidget.id)
                .transition(transition)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 24))
                    .foregroundStyle(.white.opacity(0.45))
                Text("No widgets enabled")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Button("Open Widget Settings") {
                    withAnimation { isShowingSettings = true }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
