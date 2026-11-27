import SwiftUI

/// Root SwiftUI shell mounted inside the floating `NSPanel`.
/// Animates between the compact ambient notch ears and the expanded widget switcher.
public struct NotchShellView: View {
    @Bindable public var controller: NotchPanelController
    public let registry: WidgetRegistry
    public let settings: NotchSettingsStore
    public let widgetContext: WidgetContext

    public init(
        controller: NotchPanelController,
        registry: WidgetRegistry,
        settings: NotchSettingsStore,
        widgetContext: WidgetContext
    ) {
        self.controller = controller
        self.registry = registry
        self.settings = settings
        self.widgetContext = widgetContext
    }

    public var body: some View {
        let currentSize = controller.isExpanded
            ? controller.geometry.expandedSize
            : controller.geometry.collapsedSize

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchShape(
                    topCornerRadius: controller.isExpanded ? 14 : 9,
                    bottomCornerRadius: controller.isExpanded ? 22 : 14
                )
                .fill(Color.black)
                .overlay(
                    NotchShape(
                        topCornerRadius: controller.isExpanded ? 14 : 9,
                        bottomCornerRadius: controller.isExpanded ? 22 : 14
                    )
                    .stroke(Color.white.opacity(controller.isExpanded ? 0.14 : 0.06), lineWidth: 1)
                )
                .shadow(
                    color: .black.opacity(controller.isExpanded ? 0.45 : 0.2),
                    radius: controller.isExpanded ? 20 : 6,
                    y: controller.isExpanded ? 8 : 2
                )

                if controller.isExpanded {
                    expandedBody
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    collapsedBody
                        .transition(.opacity)
                }
            }
            .frame(width: currentSize.width, height: currentSize.height)
            .contentShape(Rectangle())
            .onTapGesture {
                if !controller.isExpanded {
                    controller.expand(focusKeyWindow: true)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .onChange(of: ambientSignature) { _, _ in
            controller.refreshGeometry()
        }
    }

    private var ambientSignature: String {
        let badges = collapsedAmbientBadges()
        return "\(badges.left?.text ?? "nil")|\(badges.right?.text ?? "nil")"
    }

    private var collapsedBody: some View {
        let geom = controller.geometry
        let badges = collapsedAmbientBadges()

        return HStack(spacing: 0) {
            // Left ear
            HStack(spacing: 4) {
                if let left = badges.left {
                    ambientPill(left)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)

            // Hardware notch center cutout spacer
            if geom.hasPhysicalNotch {
                Spacer()
                    .frame(width: geom.hardwareNotchSize.width)
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 6, height: 6)
                    Text("iland")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(width: max(60, geom.hardwareNotchSize.width - 36))
            }

            // Right ear
            HStack(spacing: 4) {
                if let right = badges.right {
                    ambientPill(right)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .frame(height: geom.collapsedSize.height)
    }

    private var expandedBody: some View {
        let topClearance: CGFloat = controller.geometry.hasPhysicalNotch
            ? max(14, controller.geometry.hardwareNotchSize.height - 2)
            : 12

        return VStack(spacing: 0) {
            if controller.geometry.hasPhysicalNotch {
                HStack {
                    Text("iland")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.38))
                    Spacer()
                    Text("⌥Space")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.32))
                }
                .padding(.horizontal, 24)
                .frame(height: topClearance)
            } else {
                Spacer().frame(height: topClearance)
            }

            WidgetSwitcherView(
                registry: registry,
                widgetContext: widgetContext,
                isShowingSettings: $controller.isShowingSettings,
                isPinned: $controller.isPinned,
                onCollapse: { controller.collapse(force: true) }
            )
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
    }

    private func collapsedAmbientBadges() -> (left: CompactStatusBadge?, right: CompactStatusBadge?) {
        guard settings.showAmbientStatusInNotch else { return (nil, nil) }
        let enabled = registry.enabledWidgets
        let micCam = enabled.first(where: { $0.id == "mic-camera" })?.compactBadge
        let rightPriority = enabled.first(where: { $0.id != "mic-camera" && $0.compactBadge != nil })?.compactBadge
        let fallbackLeft = micCam ?? (rightPriority == nil ? enabled.first?.compactBadge : nil)
        return (fallbackLeft, rightPriority)
    }

    private func ambientPill(_ badge: CompactStatusBadge) -> some View {
        HStack(spacing: 4) {
            if let icon = badge.systemImage {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(badge.tone.color)
            } else {
                Circle()
                    .fill(badge.tone.color)
                    .frame(width: 6, height: 6)
            }
            if !badge.text.isEmpty {
                Text(badge.text)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }
        }
    }
}
