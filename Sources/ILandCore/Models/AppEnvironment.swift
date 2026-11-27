import Foundation
@preconcurrency import UserNotifications

/// Runtime environment checks for safe execution both inside a bundled `.app`
/// and when launched directly via `swift run`.
public enum AppEnvironment {
    public static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public static var hasCalendarUsageDescription: Bool {
        let info = Bundle.main.infoDictionary
        return info?["NSCalendarsFullAccessUsageDescription"] != nil
            || info?["NSCalendarsUsageDescription"] != nil
    }

    public static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("iland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    public static func postLocalNotificationIfSupported(title: String, body: String) {
        guard isBundledApp else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }
}
