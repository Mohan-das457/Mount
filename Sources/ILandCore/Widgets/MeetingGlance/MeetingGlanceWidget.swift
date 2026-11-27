import AppKit
import SwiftUI

@MainActor
public final class MeetingGlanceWidget: NotchWidgetDefinition {
    public let id: WidgetID = "meeting-glance"
    public let metadata = WidgetMetadata(
        id: "meeting-glance",
        title: "Meeting Glance",
        shortTitle: "Meetings",
        systemImage: "calendar",
        accentColorName: .blue,
        category: .awareness,
        summary: "See your current or next meeting with one-click join links."
    )

    public let store: MeetingGlanceStore

    public init(store: MeetingGlanceStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        guard let featured = store.featuredMeeting() else { return nil }
        let now = store.now
        let isLive = featured.startDate <= now && featured.endDate > now
        let minsUntil = Int(ceil(featured.startDate.timeIntervalSince(now) / 60))
        guard isLive || minsUntil <= 90 else { return nil }
        return CompactStatusBadge(
            text: store.compactLabel(for: featured),
            systemImage: isLive ? "video.fill" : "calendar",
            tone: isLive ? .emerald : (minsUntil <= 10 ? .amber : .blue)
        )
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        MeetingGlanceView(store: store)
    }
}

private struct MeetingGlanceView: View {
    let store: MeetingGlanceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerBar

            if store.events.isEmpty {
                emptyOrPermissionView
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.events.prefix(4)) { event in
                            meetingRow(event)
                        }
                    }
                }
            }
        }
    }

    private var headerBar: some View {
        HStack {
            Text(store.isDemoMode ? "Sample Schedule" : "Today's Schedule")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))

            Spacer()

            Button(store.isDemoMode ? "Use Live" : "Preview") {
                store.toggleDemoSchedule()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.65))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.08), in: Capsule())

            Button {
                store.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var emptyOrPermissionView: some View {
        VStack(spacing: 6) {
            Spacer()
            switch store.permissionState {
            case .notDetermined:
                Text("Connect macOS Calendar to see upcoming meetings")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                Button("Allow Calendar Access") {
                    Task { await store.requestCalendarAccess() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            case .requiresAppBundle:
                Text("Calendar TCC requires running the bundled .app")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                Text("Run ./scripts/build-app.sh or click Preview to test the UI.")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))

            case .denied, .restricted:
                Text("Calendar access is disabled in System Settings")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                Button("Open Privacy Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

            case .authorized:
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(AccentTone.emerald.color)
                Text("Clear calendar for the next 24 hours")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func meetingRow(_ event: MeetingEvent) -> some View {
        let isLive = event.startDate <= store.now && event.endDate > store.now

        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isLive ? AccentTone.emerald.color : AccentTone.blue.color)
                .frame(width: 3, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(timeRangeText(event))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("•")
                        .foregroundStyle(.white.opacity(0.3))
                    Text(store.compactLabel(for: event))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isLive ? AccentTone.emerald.color : AccentTone.blue.color)
                }
            }

            Spacer()

            if let joinURL = event.meetingURL {
                Button("Join") {
                    NSWorkspace.shared.open(joinURL)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isLive ? AccentTone.emerald.color : AccentTone.blue.color, in: Capsule())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(isLive ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 9))
    }

    private func timeRangeText(_ event: MeetingEvent) -> String {
        let start = event.startDate.formatted(date: .omitted, time: .shortened)
        let end = event.endDate.formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }
}
