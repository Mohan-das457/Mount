import EventKit
import Foundation
import Observation

public struct MeetingEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let location: String?
    public let calendarTitle: String
    public let meetingURL: URL?
    public let isAllDay: Bool

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        location: String? = nil,
        calendarTitle: String = "Calendar",
        meetingURL: URL? = nil,
        isAllDay: Bool = false
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.location = location
        self.calendarTitle = calendarTitle
        self.meetingURL = meetingURL
        self.isAllDay = isAllDay
    }
}

public enum CalendarPermissionState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
    case requiresAppBundle
}

@MainActor
public protocol CalendarEventProviding: AnyObject {
    func permissionState() -> CalendarPermissionState
    func requestAccess() async -> Bool
    func fetchUpcomingEvents(from start: Date, to end: Date) -> [MeetingEvent]
}

public enum MeetingLinkExtractor {
    private static let knownCallHosts = [
        "zoom.us",
        "meet.google.com",
        "teams.microsoft.com",
        "teams.live.com",
        "webex.com",
        "whereby.com",
        "around.co",
        "facetime.apple.com"
    ]

    public static func extractJoinURL(from url: URL?, location: String?, notes: String?) -> URL? {
        if let url, isMeetingURL(url) {
            return url
        }
        for candidate in [location, notes].compactMap({ $0 }) {
            if let detected = firstURL(in: candidate), isMeetingURL(detected) {
                return detected
            }
        }
        return url
    }

    private static func isMeetingURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return knownCallHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    private static func firstURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        return detector.firstMatch(in: text, options: [], range: range)?.url
    }
}

@MainActor
public final class EventKitCalendarProvider: CalendarEventProviding {
    private lazy var store = EKEventStore()

    public init() {}

    public func permissionState() -> CalendarPermissionState {
        guard AppEnvironment.hasCalendarUsageDescription else {
            return .requiresAppBundle
        }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .writeOnly:
            return .denied
        @unknown default:
            return .denied
        }
    }

    public func requestAccess() async -> Bool {
        guard AppEnvironment.hasCalendarUsageDescription else { return false }
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
    }

    public func fetchUpcomingEvents(from start: Date, to end: Date) -> [MeetingEvent] {
        guard permissionState() == .authorized else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                MeetingEvent(
                    id: event.eventIdentifier ?? "\(event.title ?? "")-\(event.startDate.timeIntervalSince1970)",
                    title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                        ? event.title!
                        : "Untitled Meeting",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    location: event.location,
                    calendarTitle: event.calendar?.title ?? "Calendar",
                    meetingURL: MeetingLinkExtractor.extractJoinURL(
                        from: event.url,
                        location: event.location,
                        notes: event.notes
                    ),
                    isAllDay: event.isAllDay
                )
            }
    }
}

@MainActor
@Observable
public final class MeetingGlanceStore {
    public private(set) var events: [MeetingEvent] = []
    public private(set) var permissionState: CalendarPermissionState = .notDetermined
    public var isDemoMode: Bool = false
    public private(set) var now: Date = Date()

    private let provider: CalendarEventProviding
    private var refreshTask: Task<Void, Never>?
    public var onImminentMeeting: ((MeetingEvent) -> Void)?

    public init(provider: CalendarEventProviding) {
        self.provider = provider
        refresh()
    }

    public func startMonitoring() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh(at: Date())
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    public func stopMonitoring() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    public func requestCalendarAccess() async {
        _ = await provider.requestAccess()
        refresh(at: Date())
    }

    public func toggleDemoSchedule() {
        isDemoMode.toggle()
        refresh(at: Date())
    }

    public func refresh(at referenceDate: Date = Date()) {
        now = referenceDate
        permissionState = provider.permissionState()

        if isDemoMode {
            events = Self.sampleEvents(around: referenceDate)
            return
        }

        guard permissionState == .authorized else {
            events = []
            return
        }

        let horizonEnd = Calendar.current.date(byAdding: .hour, value: 24, to: referenceDate)
            ?? referenceDate.addingTimeInterval(86_400)
        events = provider.fetchUpcomingEvents(from: referenceDate.addingTimeInterval(-3600), to: horizonEnd)
            .filter { $0.endDate > referenceDate && !$0.isAllDay }

        for event in events {
            let secondsUntil = event.startDate.timeIntervalSince(referenceDate)
            if secondsUntil >= -10 && secondsUntil <= 60 {
                onImminentMeeting?(event)
                break
            }
        }
    }

    public func currentMeeting(at date: Date? = nil) -> MeetingEvent? {
        let ref = date ?? now
        return events.first { $0.startDate <= ref && $0.endDate > ref }
    }

    public func nextUpcomingMeeting(at date: Date? = nil) -> MeetingEvent? {
        let ref = date ?? now
        return events.first { $0.startDate > ref }
    }

    public func featuredMeeting(at date: Date? = nil) -> MeetingEvent? {
        currentMeeting(at: date) ?? nextUpcomingMeeting(at: date)
    }

    public func compactLabel(for event: MeetingEvent, at date: Date? = nil) -> String {
        let ref = date ?? now
        if event.startDate <= ref && event.endDate > ref {
            let minsLeft = max(1, Int(ceil(event.endDate.timeIntervalSince(ref) / 60)))
            return "Now • \(minsLeft)m"
        }
        let minsUntil = max(1, Int(ceil(event.startDate.timeIntervalSince(ref) / 60)))
        if minsUntil < 60 {
            return "in \(minsUntil)m"
        }
        let hours = minsUntil / 60
        let rem = minsUntil % 60
        return rem == 0 ? "in \(hours)h" : "in \(hours)h \(rem)m"
    }

    private static func sampleEvents(around now: Date) -> [MeetingEvent] {
        [
            MeetingEvent(
                id: "demo-1",
                title: "Design & Notch Sync",
                startDate: now.addingTimeInterval(11 * 60),
                endDate: now.addingTimeInterval(41 * 60),
                location: "https://meet.google.com/abc-defg-hij",
                calendarTitle: "Work",
                meetingURL: URL(string: "https://meet.google.com/abc-defg-hij")
            ),
            MeetingEvent(
                id: "demo-2",
                title: "Architecture Review",
                startDate: now.addingTimeInterval(95 * 60),
                endDate: now.addingTimeInterval(140 * 60),
                location: "Room 4B",
                calendarTitle: "Engineering"
            )
        ]
    }
}
