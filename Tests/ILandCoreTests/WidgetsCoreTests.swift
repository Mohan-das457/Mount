import Foundation
import Testing
@testable import ILandCore

@MainActor
private final class MockCalendarProvider: CalendarEventProviding {
    var state: CalendarPermissionState = .authorized
    var events: [MeetingEvent] = []

    func permissionState() -> CalendarPermissionState { state }
    func requestAccess() async -> Bool { state == .authorized }
    func fetchUpcomingEvents(from start: Date, to end: Date) -> [MeetingEvent] { events }
}

@MainActor
private final class MockPasteboardClient: PasteboardClient {
    var changeCount: Int = 0
    var stored: String?

    func readString() -> String? { stored }
    func writeString(_ value: String) {
        stored = value
        changeCount += 1
    }

    func simulateExternalCopy(_ value: String) {
        stored = value
        changeCount += 1
    }
}

@MainActor
private final class MockHardwareProvider: HardwareActivityProviding {
    var snapshot = HardwareActivitySnapshot(microphones: [], cameras: [])
    var muteToggleSupported = true

    func currentSnapshot() -> HardwareActivitySnapshot { snapshot }

    func setDefaultInputMuted(_ muted: Bool) -> Bool {
        guard muteToggleSupported else { return false }
        snapshot = HardwareActivitySnapshot(
            microphones: snapshot.microphones,
            cameras: snapshot.cameras,
            defaultInputDeviceName: snapshot.defaultInputDeviceName,
            isDefaultInputMuted: muted,
            canToggleDefaultInputMute: true
        )
        return true
    }
}

@MainActor
@Suite("Starter Widgets")
struct WidgetsCoreTests {
    @Test("QuickNotesStore trims, pins, persists, and exports markdown")
    func quickNotesLifecycle() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("iland-notes-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = QuickNotesStore(storageURL: tempURL)
        #expect(store.addNote("   \n ") == nil)

        let t0 = Date(timeIntervalSince1970: 1_000)
        let first = store.addNote("  Check PR #42  ", now: t0)
        let second = store.addNote("Buy coffee beans", now: t0.addingTimeInterval(10))

        #expect(first?.text == "Check PR #42")
        #expect(second?.text == "Buy coffee beans")
        #expect(store.notes.map(\.text) == ["Buy coffee beans", "Check PR #42"])

        if let first {
            store.togglePin(id: first.id)
        }
        #expect(store.notes.map(\.text) == ["Check PR #42", "Buy coffee beans"])
        #expect(store.exportAsMarkdown().contains("[PIN] Check PR #42"))

        let reloaded = QuickNotesStore(storageURL: tempURL)
        #expect(reloaded.notes.count == 2)
        #expect(reloaded.notes.first?.isPinned == true)
    }

    @Test("MeetingLinkExtractor and MeetingGlanceStore format countdowns and links")
    func meetingGlanceLogic() {
        let extracted = MeetingLinkExtractor.extractJoinURL(
            from: nil,
            location: "Join via https://zoom.us/j/123456789?pwd=xyz",
            notes: nil
        )
        #expect(extracted?.host == "zoom.us")

        let now = Date(timeIntervalSince1970: 10_000)
        let provider = MockCalendarProvider()
        provider.events = [
            MeetingEvent(
                id: "1",
                title: "Standup",
                startDate: now.addingTimeInterval(12 * 60),
                endDate: now.addingTimeInterval(27 * 60),
                meetingURL: extracted
            )
        ]

        let store = MeetingGlanceStore(provider: provider)
        store.refresh(at: now)
        let widget = MeetingGlanceWidget(store: store)

        #expect(store.featuredMeeting(at: now)?.title == "Standup")
        #expect(store.compactLabel(for: provider.events[0], at: now) == "in 12m")
        #expect(widget.compactBadge?.text == "in 12m")

        // Advance into the live meeting window
        let during = now.addingTimeInterval(15 * 60)
        store.refresh(at: during)
        #expect(store.currentMeeting(at: during)?.id == "1")
        #expect(store.compactLabel(for: provider.events[0], at: during) == "Now • 12m")
        #expect(widget.compactBadge?.tone == .emerald)
    }

    @Test("ClipboardHistoryStore deduplicates, preserves pins on eviction, and filters")
    func clipboardHistoryBehavior() {
        let client = MockPasteboardClient()
        let store = ClipboardHistoryStore(client: client, maxEntries: 3)
        let t0 = Date(timeIntervalSince1970: 5_000)

        client.simulateExternalCopy("alpha")
        store.pollPasteboard(now: t0)
        if let alphaID = store.entries.first?.id {
            store.togglePin(id: alphaID)
        }

        client.simulateExternalCopy("beta")
        store.pollPasteboard(now: t0.addingTimeInterval(1))
        client.simulateExternalCopy("gamma")
        store.pollPasteboard(now: t0.addingTimeInterval(2))
        client.simulateExternalCopy("delta")
        store.pollPasteboard(now: t0.addingTimeInterval(3))

        // Max 3 entries: pinned "alpha" must survive eviction of oldest unpinned "beta"
        #expect(store.entries.count == 3)
        #expect(store.entries.contains(where: { $0.text == "alpha" && $0.isPinned }))
        #expect(!store.entries.contains(where: { $0.text == "beta" }))

        store.searchQuery = "gam"
        #expect(store.filteredEntries.map(\.text) == ["gamma"])

        if let gamma = store.filteredEntries.first {
            store.copyToPasteboard(id: gamma.id, at: t0.addingTimeInterval(4))
            #expect(client.stored == "gamma")
        }
    }

    @Test("MicCameraStore tracks hardware transitions, badges, and mute toggle")
    func micCameraMonitoring() {
        let provider = MockHardwareProvider()
        provider.snapshot = HardwareActivitySnapshot(
            microphones: [HardwareDeviceSnapshot(id: "m1", name: "Studio Mic", kind: .microphone, isRunning: false)],
            cameras: [HardwareDeviceSnapshot(id: "c1", name: "FaceTime HD", kind: .camera, isRunning: false)],
            defaultInputDeviceName: "Studio Mic",
            isDefaultInputMuted: false,
            canToggleDefaultInputMute: true
        )

        let store = MicCameraStore(provider: provider)
        #expect(store.compactBadge == nil)

        provider.snapshot = HardwareActivitySnapshot(
            microphones: [HardwareDeviceSnapshot(id: "m1", name: "Studio Mic", kind: .microphone, isRunning: true)],
            cameras: [HardwareDeviceSnapshot(id: "c1", name: "FaceTime HD", kind: .camera, isRunning: false)],
            defaultInputDeviceName: "Studio Mic",
            isDefaultInputMuted: false,
            canToggleDefaultInputMute: true
        )
        store.refresh()
        #expect(store.compactBadge?.text == "Mic")
        #expect(store.history.count == 1)

        provider.snapshot = HardwareActivitySnapshot(
            microphones: [HardwareDeviceSnapshot(id: "m1", name: "Studio Mic", kind: .microphone, isRunning: true)],
            cameras: [HardwareDeviceSnapshot(id: "c1", name: "FaceTime HD", kind: .camera, isRunning: true)],
            defaultInputDeviceName: "Studio Mic",
            isDefaultInputMuted: false,
            canToggleDefaultInputMute: true
        )
        store.refresh()
        #expect(store.compactBadge?.text == "Cam•Mic")

        store.toggleMuteDefaultInput()
        #expect(store.snapshot.isDefaultInputMuted == true)
    }

    @Test("FocusTimerStore counts down, completes focus session, and formats badge")
    func focusTimerLifecycle() {
        var soundCount = 0
        let store = FocusTimerStore(initialPreset: .sprint15) {
            soundCount += 1
        }
        let widget = FocusTimerWidget(store: store)

        #expect(store.formattedRemaining == "15:00")
        #expect(widget.compactBadge == nil)

        store.start()
        store.tick()
        #expect(store.formattedRemaining == "14:59")
        #expect(widget.compactBadge?.text == "14:59")

        // Tick remaining seconds down to completion
        for _ in 0..<(14 * 60 + 59) {
            store.tick()
        }
        #expect(store.remainingSeconds == 0)
        #expect(store.isRunning == false)
        #expect(store.completedSessionsToday == 1)
        #expect(soundCount == 1)

        // Break completion should not increment focus session count
        store.selectPreset(.break5)
        store.start()
        for _ in 0..<(5 * 60) {
            store.tick()
        }
        #expect(store.completedSessionsToday == 1)
        #expect(soundCount == 2)
    }
}
