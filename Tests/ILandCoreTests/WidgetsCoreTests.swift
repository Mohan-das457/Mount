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
private final class MockMusicProvider: MusicControlProviding {
    var currentInfo = NowPlayingInfo()
    var lastCommand: String?

    func fetchNowPlaying(preferredApp: String) async -> NowPlayingInfo { currentInfo }
    func playPause(app: String) async { lastCommand = "playPause:\(app)" }
    func nextTrack(app: String) async { lastCommand = "next:\(app)" }
    func previousTrack(app: String) async { lastCommand = "prev:\(app)" }
    func seek(to seconds: Double, app: String) async { lastCommand = "seek:\(Int(seconds)):\(app)" }
    func setVolume(_ volume: Double, app: String) async { lastCommand = "vol:\(Int(volume * 100)):\(app)" }
}

@MainActor
private final class MockLaunchAtLoginService: LaunchAtLoginProviding {
    var isSupported: Bool = true
    var storedStatus: LaunchAtLoginStatus = .disabled
    var openedSettings = false

    func currentStatus() -> LaunchAtLoginStatus {
        isSupported ? storedStatus : .unsupported
    }

    func setEnabled(_ enabled: Bool) throws {
        storedStatus = enabled ? .enabled : .disabled
    }

    func openSystemSettings() {
        openedSettings = true
    }
}

@MainActor
private final class MockSystemStatsProvider: SystemStatsProviding {
    var nextSnapshot = SystemStatsSnapshot()
    func sample(at now: Date) -> SystemStatsSnapshot { nextSnapshot }
}

@MainActor
private final class MockBatteryProvider: BatteryProviding {
    var nextSnapshot = BatterySnapshot()
    func currentSnapshot() -> BatterySnapshot { nextSnapshot }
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

    @Test("MusicControlService parses Music and Spotify payloads and store updates controls")
    func musicControlLifecycle() async {
        let appleMusic = MusicControlService.parseTrackPayload(
            "Starlight|||Muse|||Black Holes|||240.5|||60.2|||true|||80",
            appName: "Music"
        )
        #expect(appleMusic?.title == "Starlight")
        #expect(appleMusic?.duration == 240.5)
        #expect(appleMusic?.sourceApp == "Music")
        #expect(appleMusic?.volume == 0.8)

        let spotify = MusicControlService.parseTrackPayload(
            "Midnight|||M83|||Hurry Up|||243000|||45,5|||false|||65",
            appName: "Spotify"
        )
        #expect(spotify?.duration == 243.0)
        #expect(spotify?.elapsed == 45.5)
        #expect(spotify?.isPlaying == false)

        let provider = MockMusicProvider()
        provider.currentInfo = spotify!
        let store = MusicControlStore(provider: provider)
        await store.refresh()
        #expect(store.activeApp == "Spotify")
        #expect(store.compactBadge?.text == "Paused")

        store.togglePlayPause()
        #expect(store.nowPlaying.isPlaying == true)
    }

    @Test("NotificationStore triggers RGB glow profiles, classifies calls/messages, and clears cleanly")
    func notificationAndRGBGlowLifecycle() {
        #expect(RGBGlow.classify(appName: "FaceTime", title: "Incoming Call", body: "Anjali") == .call)
        #expect(RGBGlow.classify(appName: "WhatsApp", title: "Alex", body: "Hey!") == .message)
        #expect(RGBGlow.classify(appName: "Calendar", title: "Standup", body: "In 1 min") == .reminder)

        let store = NotificationStore(autoFadeGlow: false)
        let notif = ILandNotification(appName: "Messages", title: "Sam", body: "Lunch?", kind: .message)
        #expect(store.ingest(notif, deduplicationWindowSeconds: 5) == true)
        #expect(store.ingest(notif, deduplicationWindowSeconds: 5) == false)
        #expect(store.isGlowing == true)
        #expect(store.activeGlow?.kind == .message)

        let call = ILandNotification(appName: "FaceTime", title: "Incoming Call", body: "Ravi", kind: .call)
        store.ingest(call)
        #expect(store.activeGlow?.kind == .call)
        #expect(store.activeGlow?.rotationDegreesPerSecond ?? 0 > RGBGlow.profile(for: .message).rotationDegreesPerSecond)
        #expect(store.compactBadge()?.text == "Call")

        store.dismissAll()
        #expect(store.unreadCount == 0)
        #expect(store.isGlowing == false)
        #expect(store.activeGlow == nil)
    }

    @Test("NotchSettingsStore decodes legacy JSON without rgbGlowEnabled preserving preferences")
    func legacySettingsDecode() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("iland-legacy-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let legacyJSON = """
        {
          "collapseDelaySeconds": 0.6,
          "disabledWidgetIDs": ["focus-timer"],
          "expandOnHover": false,
          "orderedWidgetIDs": ["quick-notes", "focus-timer"],
          "showAmbientStatusInNotch": true
        }
        """
        try Data(legacyJSON.utf8).write(to: tempURL)
        let settings = NotchSettingsStore(storageURL: tempURL)
        #expect(settings.expandOnHover == false)
        #expect(settings.rgbGlowEnabled == true)
        #expect(settings.orderedWidgetIDs == ["quick-notes", "focus-timer"])
        #expect(settings.isEnabled(widgetID: "focus-timer") == false)
    }

    @Test("LaunchAtLoginController toggles enabled state and handles unsupported/approval status")
    func launchAtLoginLifecycle() {
        let service = MockLaunchAtLoginService()
        let controller = LaunchAtLoginController(service: service)

        #expect(controller.isSupported == true)
        #expect(controller.isEnabled == false)

        controller.toggle()
        #expect(controller.isEnabled == true)
        #expect(controller.status == .enabled)

        controller.toggle()
        #expect(controller.isEnabled == false)

        service.storedStatus = .requiresApproval
        controller.refresh()
        #expect(controller.requiresApproval == true)
        controller.openLoginItemsSettings()
        #expect(service.openedSettings == true)

        service.isSupported = false
        controller.refresh()
        #expect(controller.status == .unsupported)
    }

    @Test("SystemStatsStore computes memory summary, network rates, and high-CPU notch badge")
    func systemStatsBehavior() {
        let provider = MockSystemStatsProvider()
        provider.nextSnapshot = SystemStatsSnapshot(
            cpuPercent: 28,
            memoryUsedBytes: 8 * 1_073_741_824,
            memoryTotalBytes: 16 * 1_073_741_824,
            downloadBytesPerSec: 2_621_440,
            uploadBytesPerSec: 512_000,
            thermal: .nominal
        )
        let store = SystemStatsStore(provider: provider)
        #expect(store.snapshot.memoryPercent == 50)
        #expect(store.snapshot.formattedMemorySummary == "8.0 / 16 GB")
        #expect(SystemStatsSnapshot.formatRate(provider.nextSnapshot.downloadBytesPerSec) == "2.5 MB/s")
        #expect(store.compactBadge == nil)

        store.pinBadgeToNotch = true
        #expect(store.compactBadge?.text == "28%")

        store.pinBadgeToNotch = false
        provider.nextSnapshot = SystemStatsSnapshot(cpuPercent: 86, thermal: .serious)
        store.refresh()
        #expect(store.compactBadge?.tone == .coral)
        #expect(store.compactBadge?.isPulsing == true)
    }

    @Test("BatteryStore formats durations, emits single low-battery warning, and resets on AC")
    func batteryStoreLifecycle() {
        let provider = MockBatteryProvider()
        provider.nextSnapshot = BatterySnapshot(
            hasBattery: true,
            percentage: 48,
            isCharging: false,
            isCharged: false,
            powerSource: .battery,
            minutesRemaining: 138
        )
        var warnings: [Int] = []
        let store = BatteryStore(provider: provider)
        store.onLowBatteryWarning = { warnings.append($0) }

        #expect(store.snapshot.statusDescription == "2h 18m remaining")
        #expect(store.compactBadge == nil)

        provider.nextSnapshot = BatterySnapshot(
            hasBattery: true,
            percentage: 14,
            isCharging: false,
            isCharged: false,
            powerSource: .battery
        )
        store.refresh()
        store.refresh()
        #expect(warnings == [14])
        #expect(store.compactBadge?.tone == .coral)

        provider.nextSnapshot = BatterySnapshot(
            hasBattery: true,
            percentage: 19,
            isCharging: true,
            isCharged: false,
            powerSource: .acPower,
            minutesRemaining: 55
        )
        store.refresh()
        #expect(store.compactBadge?.systemImage == "bolt.fill")
        #expect(store.snapshot.statusDescription == "Charging • 55m to full")
    }

    @Test("MiniCalculatorEngine evaluates math, percentages, conversions, and partial expressions safely")
    func miniCalculatorEvaluations() {
        #expect(MiniCalculatorEngine.evaluate("18% of 2400")?.formattedValue == "432")
        #expect(MiniCalculatorEngine.evaluate("200 + 15%")?.formattedValue == "230")
        #expect(MiniCalculatorEngine.evaluate("5kg to lb")?.formattedValue == "11.0231 lb")
        #expect(MiniCalculatorEngine.evaluate("100c to f")?.formattedValue == "212 °F")
        #expect(MiniCalculatorEngine.evaluate("2gb to mb")?.formattedValue == "2048 MB")
        #expect(MiniCalculatorEngine.evaluate("(12 + 8) * 3 - 4")?.formattedValue == "56")
        #expect(MiniCalculatorEngine.evaluate("18 * (") == nil)

        let store = MiniCalculatorStore()
        store.query = "5kg to lb"
        store.commitCurrentResult()
        #expect(store.history.count == 1)
    }

    @Test("ShortcutLauncherStore persists added/removed shortcuts cleanly")
    func shortcutLauncherPersistence() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("iland-shortcuts-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ShortcutLauncherStore(storageURL: tempURL, seedDefaults: false)
        let added = store.addCustom(title: "Localhost", target: "https://example.com", kind: .url)
        #expect(added != nil)
        #expect(store.items.count == 1)

        let reloaded = ShortcutLauncherStore(storageURL: tempURL, seedDefaults: false)
        #expect(reloaded.items.map(\.title) == ["Localhost"])

        if let id = reloaded.items.first?.id {
            reloaded.removeItem(id: id)
        }
        #expect(reloaded.items.isEmpty)
    }
}
