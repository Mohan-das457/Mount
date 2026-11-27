import SwiftUI

@MainActor
public final class NotificationPeekWidget: NotchWidgetDefinition {
    public let id: WidgetID = "notification-peek"
    public let metadata = WidgetMetadata(
        id: "notification-peek",
        title: "Notifications",
        shortTitle: "Alerts",
        systemImage: "bell.badge.fill",
        accentColorName: .coral,
        category: .awareness,
        summary: "Live alerts & incoming calls with RGB notch edge lighting."
    )

    public let store: NotificationStore
    public let monitor: SystemNotificationMonitor?
    public weak var settings: NotchSettingsStore?

    public init(store: NotificationStore, monitor: SystemNotificationMonitor? = nil, settings: NotchSettingsStore? = nil) {
        self.store = store
        self.monitor = monitor
        self.settings = settings
    }

    public var compactBadge: CompactStatusBadge? {
        store.compactBadge()
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        NotificationPeekView(store: store, monitor: monitor, settings: settings)
    }
}

private struct NotificationPeekView: View {
    let store: NotificationStore
    let monitor: SystemNotificationMonitor?
    weak var settings: NotchSettingsStore?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerBar

            if store.activeNotifications.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(store.activeNotifications.prefix(6)) { notif in
                            notificationRow(notif)
                        }
                    }
                }
            }
        }
        .onAppear {
            monitor?.refreshPermissionState()
        }
    }

    private var rgbToggleButton: some View {
        let isOn = settings?.rgbGlowEnabled ?? true
        return Button {
            settings?.rgbGlowEnabled.toggle()
        } label: {
            Image(systemName: isOn ? "light.max" : "light.min")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isOn ? AccentTone.violet.color : .white.opacity(0.38))
                .frame(width: 24, height: 24)
                .background(
                    (isOn ? AccentTone.violet.color.opacity(0.18) : Color.white.opacity(0.07)),
                    in: RoundedRectangle(cornerRadius: 7)
                )
        }
        .buttonStyle(.plain)
        .help(isOn ? "RGB Light ON — tap to turn off" : "RGB Light OFF — tap to turn on")
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Text("Alerts")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))

            if store.unreadCount > 0 {
                Text("\(store.unreadCount)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AccentTone.coral.color, in: Capsule())
            }

            if let monitor {
                if monitor.isAccessibilityGranted {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(AccentTone.emerald.color)
                            .frame(width: 5, height: 5)
                        Text("Live")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(AccentTone.emerald.color)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AccentTone.emerald.color.opacity(0.12), in: Capsule())
                } else {
                    Button {
                        monitor.requestAccessibilityPermission()
                    } label: {
                        Label("Enable Live Banners", systemImage: "lock.open")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(AccentTone.amber.color)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(AccentTone.amber.color.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Grant Accessibility access so iland can read Notification Center banners for RGB alerts.")
                }
            }

            Spacer()

            HStack(spacing: 4) {
                if settings != nil {
                    rgbToggleButton
                }

                demoButton("phone.fill", kind: .call, tip: "Test Call RGB")
                demoButton("bubble.left.fill", kind: .message, tip: "Test Message RGB")
                demoButton("bell.fill", kind: .reminder, tip: "Test Alert RGB")

                if store.isGlowing {
                    Button {
                        store.stopGlow()
                    } label: {
                        Image(systemName: "light.min")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .help("Stop RGB glow")
                }

                if store.unreadCount > 0 {
                    Button("Clear") {
                        store.dismissAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }
            }
        }
    }

    private func demoButton(_ icon: String, kind: NotificationKind, tip: String) -> some View {
        let tone = RGBGlow.color(for: kind)
        return Button {
            store.injectDemo(kind)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tone.color)
                .frame(width: 24, height: 24)
                .background(tone.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(tip)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.35))
            Text("No active alerts")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
            Text("Incoming calls & notifications light up the notch with RGB. Tap icons above to preview.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func notificationRow(_ notif: ILandNotification) -> some View {
        let tone = RGBGlow.color(for: notif.kind)
        return HStack(spacing: 10) {
            Image(systemName: notif.kind.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tone.color)
                .frame(width: 28, height: 28)
                .background(tone.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(notif.appName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text(notif.receivedAt, style: .relative)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.38))
                }
                Text(notif.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !notif.body.isEmpty {
                    Text(notif.body)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }

            Button {
                store.dismiss(id: notif.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.38))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tone.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tone.color.opacity(0.24), lineWidth: 1)
        )
    }
}
