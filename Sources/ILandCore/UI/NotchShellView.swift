import SwiftUI

/// Shared ear badge placement logic used by both `NotchShellView` and `NotchPanelController`
/// so collapsed notch geometry and displayed ear pills stay synchronized.
@MainActor
public enum AmbientBadgeLayout {
    public static func badges(
        from registry: WidgetRegistry,
        showAmbient: Bool,
        isNotificationGlowing: Bool
    ) -> (left: CompactStatusBadge?, right: CompactStatusBadge?) {
        guard showAmbient else { return (nil, nil) }
        let enabled = registry.enabledWidgets
        let micCam = enabled.first(where: { $0.id == "mic-camera" })?.compactBadge
        let notif = enabled.first(where: { $0.id == "notification-peek" })?.compactBadge
        let other = enabled.first(where: {
            $0.id != "mic-camera" && $0.id != "notification-peek" && $0.compactBadge != nil
        })?.compactBadge

        if isNotificationGlowing {
            // During active RGB glow, ensure the notification/call badge is always visible.
            let left = micCam ?? (other != nil ? notif : nil)
            let right = (micCam != nil) ? (notif ?? other) : (other ?? notif)
            return (left, right)
        }

        let right = other ?? notif
        let left = micCam
        return (left, right)
    }
}

/// Root SwiftUI shell mounted inside the floating `NSPanel`.
/// Animates between the compact ambient notch ears and the expanded widget switcher,
/// and renders a live rotating RGB edge light when notifications or calls arrive.
public struct NotchShellView: View {
    @Bindable public var controller: NotchPanelController
    public let registry: WidgetRegistry
    public let settings: NotchSettingsStore
    public let widgetContext: WidgetContext
    public let notificationStore: NotificationStore?
    public let launchAtLogin: LaunchAtLoginController?

    public init(
        controller: NotchPanelController,
        registry: WidgetRegistry,
        settings: NotchSettingsStore,
        widgetContext: WidgetContext,
        notificationStore: NotificationStore? = nil,
        launchAtLogin: LaunchAtLoginController? = nil
    ) {
        self.controller = controller
        self.registry = registry
        self.settings = settings
        self.widgetContext = widgetContext
        self.notificationStore = notificationStore
        self.launchAtLogin = launchAtLogin
    }

    public var body: some View {
        let currentSize = controller.isExpanded
            ? controller.geometry.expandedSize
            : controller.geometry.collapsedSize

        let glowProfile = notificationStore?.activeGlow
        let isRGBActive = settings.rgbGlowEnabled
            && (notificationStore?.isGlowing ?? false)
            && glowProfile != nil

        let topRadius: CGFloat = controller.isExpanded ? 14 : 9
        let bottomRadius: CGFloat = controller.isExpanded ? 22 : 14

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Animated RGB edge halo & crisp neon rim when a call/notification arrives
                if isRGBActive, let glowProfile {
                    RGBNotchBorderOverlay(
                        topCornerRadius: topRadius,
                        bottomCornerRadius: bottomRadius,
                        profile: glowProfile
                    )
                    .transition(.opacity)
                }

                // Core black notch surface
                NotchShape(topCornerRadius: topRadius, bottomCornerRadius: bottomRadius)
                    .fill(Color.black)
                    .overlay(
                        NotchShape(topCornerRadius: topRadius, bottomCornerRadius: bottomRadius)
                            .stroke(
                                Color.white.opacity(isRGBActive ? 0.08 : (controller.isExpanded ? 0.14 : 0.06)),
                                lineWidth: 1
                            )
                    )
                    .shadow(
                        color: .black.opacity(controller.isExpanded ? 0.45 : 0.24),
                        radius: controller.isExpanded ? 18 : 6,
                        y: controller.isExpanded ? 8 : 2
                    )

                // Crisp RGB edge rim overlaid cleanly above the black bezel
                if isRGBActive, let glowProfile {
                    RGBNotchRimStroke(
                        topCornerRadius: topRadius,
                        bottomCornerRadius: bottomRadius,
                        profile: glowProfile
                    )
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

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
                    if isRGBActive {
                        registry.select("notification-peek")
                    }
                    controller.expand(focusKeyWindow: true)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: isRGBActive)
            .animation(.easeInOut(duration: 0.25), value: notificationStore?.glowSequence ?? 0)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .onChange(of: ambientSignature) { _, _ in
            controller.refreshGeometry()
        }
    }

    private var ambientSignature: String {
        let badges = AmbientBadgeLayout.badges(
            from: registry,
            showAmbient: settings.showAmbientStatusInNotch,
            isNotificationGlowing: notificationStore?.isGlowing ?? false
        )
        return "\(badges.left?.text ?? "nil")|\(badges.right?.text ?? "nil")|\(notificationStore?.isGlowing ?? false)"
    }

    private var collapsedBody: some View {
        let geom = controller.geometry
        let badges = AmbientBadgeLayout.badges(
            from: registry,
            showAmbient: settings.showAmbientStatusInNotch,
            isNotificationGlowing: notificationStore?.isGlowing ?? false
        )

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
                settings: settings,
                launchAtLogin: launchAtLogin,
                widgetContext: widgetContext,
                isShowingSettings: $controller.isShowingSettings,
                isPinned: $controller.isPinned,
                onCollapse: { controller.collapse(force: true) }
            )
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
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

private enum RGBPalette {
    static let fullSpectrum: [Color] = [
        Color(red: 1.0, green: 0.22, blue: 0.35),
        Color(red: 1.0, green: 0.62, blue: 0.12),
        Color(red: 0.98, green: 0.92, blue: 0.22),
        Color(red: 0.18, green: 0.95, blue: 0.52),
        Color(red: 0.15, green: 0.85, blue: 1.0),
        Color(red: 0.36, green: 0.48, blue: 1.0),
        Color(red: 0.78, green: 0.32, blue: 1.0),
        Color(red: 1.0, green: 0.22, blue: 0.35)
    ]

    static let callSpectrum: [Color] = [
        Color(red: 0.12, green: 1.0, blue: 0.56),
        Color(red: 0.08, green: 0.92, blue: 1.0),
        Color(red: 0.32, green: 0.54, blue: 1.0),
        Color(red: 0.92, green: 0.24, blue: 1.0),
        Color(red: 1.0, green: 0.28, blue: 0.45),
        Color(red: 0.12, green: 1.0, blue: 0.56)
    ]

    static func colors(for kind: NotificationKind) -> [Color] {
        kind == .call ? callSpectrum : fullSpectrum
    }
}

/// Soft ambient outer RGB halo behind the notch panel.
private struct RGBNotchBorderOverlay: View {
    let topCornerRadius: CGFloat
    let bottomCornerRadius: CGFloat
    let profile: RGBGlowProfile

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            let angleDeg = (elapsed * profile.rotationDegreesPerSecond).truncatingRemainder(dividingBy: 360)
            let pulseRate = profile.kind == .call ? 6.2 : 3.2
            let pulse = 0.70 + 0.30 * sin(elapsed * pulseRate)
            let gradient = AngularGradient(
                gradient: Gradient(colors: RGBPalette.colors(for: profile.kind)),
                center: .center,
                startAngle: .degrees(angleDeg),
                endAngle: .degrees(angleDeg + 360)
            )

            NotchShape(topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius)
                .stroke(gradient, lineWidth: profile.kind == .call ? 5.5 : 4.2)
                .blur(radius: profile.kind == .call ? 8 : 6.5)
                .opacity(pulse * profile.intensity)
        }
    }
}

/// Crisp neon RGB edge line hugging the outer edge of the notch island.
private struct RGBNotchRimStroke: View {
    let topCornerRadius: CGFloat
    let bottomCornerRadius: CGFloat
    let profile: RGBGlowProfile

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            let angleDeg = (elapsed * profile.rotationDegreesPerSecond).truncatingRemainder(dividingBy: 360)
            let gradient = AngularGradient(
                gradient: Gradient(colors: RGBPalette.colors(for: profile.kind)),
                center: .center,
                startAngle: .degrees(angleDeg),
                endAngle: .degrees(angleDeg + 360)
            )

            NotchShape(topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius)
                .stroke(gradient, lineWidth: profile.kind == .call ? 2.4 : 1.75)
                .opacity(profile.intensity)
        }
    }
}
