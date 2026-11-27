import Foundation
import Observation

public enum NotificationKind: String, Equatable, Sendable {
    case call
    case message
    case reminder
    case general
    case music

    public var icon: String {
        switch self {
        case .call:     "phone.fill"
        case .message:  "bubble.left.fill"
        case .reminder: "bell.fill"
        case .general:  "app.badge.fill"
        case .music:    "music.note"
        }
    }
}

public struct ILandNotification: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let appName: String
    public let title: String
    public let body: String
    public let kind: NotificationKind
    public let receivedAt: Date
    public var isDismissed: Bool

    public init(
        id: UUID = UUID(),
        appName: String,
        title: String,
        body: String,
        kind: NotificationKind = .general,
        receivedAt: Date = Date(),
        isDismissed: Bool = false
    ) {
        self.id = id
        self.appName = appName
        self.title = title
        self.body = body
        self.kind = kind
        self.receivedAt = receivedAt
        self.isDismissed = isDismissed
    }

    public var isCall: Bool { kind == .call }
}

/// RGB notch light configuration for notifications and incoming calls.
public struct RGBGlowProfile: Equatable, Sendable {
    public let tone: AccentTone
    public let kind: NotificationKind
    public let durationSeconds: Double
    public let rotationDegreesPerSecond: Double
    public let intensity: Double

    public init(
        tone: AccentTone,
        kind: NotificationKind,
        durationSeconds: Double,
        rotationDegreesPerSecond: Double,
        intensity: Double
    ) {
        self.tone = tone
        self.kind = kind
        self.durationSeconds = durationSeconds
        self.rotationDegreesPerSecond = rotationDegreesPerSecond
        self.intensity = intensity
    }
}

public enum RGBGlow {
    public static func color(for kind: NotificationKind) -> AccentTone {
        switch kind {
        case .call:     .emerald
        case .message:  .blue
        case .reminder: .amber
        case .general:  .violet
        case .music:    .violet
        }
    }

    public static func profile(for kind: NotificationKind) -> RGBGlowProfile {
        switch kind {
        case .call:
            return RGBGlowProfile(
                tone: .emerald,
                kind: .call,
                durationSeconds: 8.0,
                rotationDegreesPerSecond: 145,
                intensity: 1.0
            )
        case .message:
            return RGBGlowProfile(
                tone: .blue,
                kind: .message,
                durationSeconds: 5.0,
                rotationDegreesPerSecond: 90,
                intensity: 0.9
            )
        case .reminder:
            return RGBGlowProfile(
                tone: .amber,
                kind: .reminder,
                durationSeconds: 5.0,
                rotationDegreesPerSecond: 80,
                intensity: 0.85
            )
        case .general:
            return RGBGlowProfile(
                tone: .violet,
                kind: .general,
                durationSeconds: 4.5,
                rotationDegreesPerSecond: 75,
                intensity: 0.85
            )
        case .music:
            return RGBGlowProfile(
                tone: .violet,
                kind: .music,
                durationSeconds: 4.0,
                rotationDegreesPerSecond: 60,
                intensity: 0.80
            )
        }
    }

    /// Infers whether an alert represents an incoming call, message, reminder, or general notification.
    public static func classify(appName: String, title: String, body: String) -> NotificationKind {
        let combined = "\(appName) \(title) \(body)".lowercased()
        let callTerms = [
            "incoming call",
            "facetime",
            "is calling",
            "video call",
            "audio call",
            "phone call",
            "ringing",
            "huddle"
        ]
        if callTerms.contains(where: { combined.contains($0) }) {
            return .call
        }

        let messageApps = ["messages", "whatsapp", "slack", "discord", "telegram", "mail", "imessage"]
        if messageApps.contains(where: { combined.contains($0) }) {
            return .message
        }

        let reminderApps = ["calendar", "reminders", "focus", "meeting", "alarm", "timer"]
        if reminderApps.contains(where: { combined.contains($0) }) {
            return .reminder
        }

        return .general
    }
}

@MainActor
@Observable
public final class NotificationStore {
    public private(set) var notifications: [ILandNotification] = []
    public private(set) var activeGlow: RGBGlowProfile?
    public private(set) var isGlowing: Bool = false
    public private(set) var glowSequence: UInt64 = 0

    private var glowTask: Task<Void, Never>?
    private let autoFadeGlow: Bool

    public var unreadCount: Int {
        notifications.filter { !$0.isDismissed }.count
    }

    public var activeNotifications: [ILandNotification] {
        notifications.filter { !$0.isDismissed }
    }

    public var hasActiveCall: Bool {
        activeNotifications.contains { $0.isCall }
    }

    public init(autoFadeGlow: Bool = true) {
        self.autoFadeGlow = autoFadeGlow
    }

    @discardableResult
    public func ingest(_ notification: ILandNotification, deduplicationWindowSeconds: TimeInterval = 0) -> Bool {
        if deduplicationWindowSeconds > 0 {
            let cutoff = notification.receivedAt.addingTimeInterval(-deduplicationWindowSeconds)
            let isDuplicate = notifications.prefix(15).contains { existing in
                !existing.isDismissed &&
                    existing.receivedAt >= cutoff &&
                    existing.appName == notification.appName &&
                    existing.title == notification.title &&
                    existing.body == notification.body
            }
            if isDuplicate { return false }
        }

        notifications.insert(notification, at: 0)
        if notifications.count > 50 {
            notifications.removeLast(notifications.count - 50)
        }
        triggerGlow(for: notification.kind)
        return true
    }

    public func dismiss(id: UUID) {
        guard let idx = notifications.firstIndex(where: { $0.id == id }) else { return }
        notifications[idx].isDismissed = true
        if activeNotifications.isEmpty {
            stopGlow()
        }
    }

    public func dismissAll() {
        for idx in notifications.indices {
            notifications[idx].isDismissed = true
        }
        stopGlow()
    }

    public func triggerGlow(for kind: NotificationKind) {
        let profile = RGBGlow.profile(for: kind)
        activeGlow = profile
        isGlowing = true
        glowSequence &+= 1
        glowTask?.cancel()

        guard autoFadeGlow else { return }
        glowTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(profile.durationSeconds))
            guard !Task.isCancelled else { return }
            self?.isGlowing = false
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            if self?.isGlowing == false {
                self?.activeGlow = nil
            }
        }
    }

    /// Re-fires the RGB glow for the given kind without ingesting a new notification.
    /// Use for retriggering call glow when mic/camera re-activates during an ongoing call.
    public func retriggerGlow(for kind: NotificationKind) {
        triggerGlow(for: kind)
    }

    public func stopGlow() {
        glowTask?.cancel()
        glowTask = nil
        isGlowing = false
        activeGlow = nil
    }

    public func injectDemo(_ kind: NotificationKind) {
        let demos: [NotificationKind: (String, String, String)] = [
            .call:     ("FaceTime", "Incoming Call", "Anjali is calling…"),
            .message:  ("Messages", "Anjali", "Hey, are you free tonight?"),
            .reminder: ("Calendar", "Team Standup", "Starting in 1 minute"),
            .general:  ("Slack", "New mention", "You were mentioned in #dev"),
            .music:    ("Music", "Now Playing", "Blinding Lights — The Weeknd")
        ]
        guard let sample = demos[kind] else { return }
        ingest(ILandNotification(
            appName: sample.0,
            title: sample.1,
            body: sample.2,
            kind: kind
        ))
    }

    public func compactBadge() -> CompactStatusBadge? {
        guard unreadCount > 0 || isGlowing else { return nil }
        if isGlowing, activeGlow?.kind == .call {
            return CompactStatusBadge(
                text: "Call",
                systemImage: "phone.fill",
                tone: .emerald,
                isPulsing: true
            )
        }
        let top = activeNotifications.first
        let badgeText = unreadCount > 9 ? "9+" : "\(max(1, unreadCount))"
        return CompactStatusBadge(
            text: badgeText,
            systemImage: top?.kind.icon ?? "bell.badge.fill",
            tone: activeGlow?.tone ?? (top.map { RGBGlow.color(for: $0.kind) } ?? .blue),
            isPulsing: isGlowing
        )
    }
}
