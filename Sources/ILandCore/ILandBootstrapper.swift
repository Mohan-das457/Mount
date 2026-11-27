import Foundation

/// Composition root that builds persistent stores, registers all built-in widgets,
/// and starts the floating notch panel + menu bar status item.
@MainActor
public final class ILandCoordinator {
    public let settingsStore: NotchSettingsStore
    public let registry: WidgetRegistry
    public let panelController: NotchPanelController
    public let menuBarController: MenuBarController

    public let quickNotesStore: QuickNotesStore
    public let meetingGlanceStore: MeetingGlanceStore
    public let clipboardStore: ClipboardHistoryStore
    public let micCameraStore: MicCameraStore
    public let focusTimerStore: FocusTimerStore
    public let musicControlStore: MusicControlStore
    public let notificationStore: NotificationStore
    public let systemNotificationMonitor: SystemNotificationMonitor
    public let systemStatsStore: SystemStatsStore
    public let batteryStore: BatteryStore
    public let miniCalculatorStore: MiniCalculatorStore
    public let shortcutLauncherStore: ShortcutLauncherStore
    public let launchAtLoginController: LaunchAtLoginController

    private var alertedMeetingIDs: Set<String> = []

    public init(supportDirectory: URL = AppEnvironment.applicationSupportDirectory) {
        self.settingsStore = NotchSettingsStore(
            storageURL: supportDirectory.appendingPathComponent("settings.json")
        )
        self.registry = WidgetRegistry(settings: settingsStore)

        self.quickNotesStore = QuickNotesStore(
            storageURL: supportDirectory.appendingPathComponent("quick-notes.json")
        )
        self.meetingGlanceStore = MeetingGlanceStore(provider: EventKitCalendarProvider())
        self.clipboardStore = ClipboardHistoryStore()
        self.micCameraStore = MicCameraStore()
        self.focusTimerStore = FocusTimerStore()
        self.notificationStore = NotificationStore()
        self.musicControlStore = MusicControlStore(notificationStore: notificationStore)
        self.systemNotificationMonitor = SystemNotificationMonitor(notificationStore: notificationStore)
        self.systemStatsStore = SystemStatsStore()
        self.batteryStore = BatteryStore()
        self.miniCalculatorStore = MiniCalculatorStore()
        self.shortcutLauncherStore = ShortcutLauncherStore(
            storageURL: supportDirectory.appendingPathComponent("shortcuts.json")
        )
        self.launchAtLoginController = LaunchAtLoginController()

        // Register all widgets — adding a new one is a single line here.
        registry.register(QuickNotesWidget(store: quickNotesStore))
        registry.register(MeetingGlanceWidget(store: meetingGlanceStore))
        registry.register(ClipboardHistoryWidget(store: clipboardStore))
        registry.register(MicCameraWidget(store: micCameraStore))
        registry.register(FocusTimerWidget(store: focusTimerStore))
        registry.register(MusicControlWidget(store: musicControlStore))
        registry.register(NotificationPeekWidget(store: notificationStore, monitor: systemNotificationMonitor, settings: settingsStore))
        registry.register(SystemStatsWidget(store: systemStatsStore))
        registry.register(BatteryWidget(store: batteryStore))
        registry.register(MiniCalculatorWidget(store: miniCalculatorStore))
        registry.register(ShortcutLauncherWidget(store: shortcutLauncherStore))

        self.panelController = NotchPanelController(
            registry: registry,
            settings: settingsStore,
            notificationStore: notificationStore,
            launchAtLogin: launchAtLoginController
        )
        self.menuBarController = MenuBarController(
            panelController: panelController,
            registry: registry,
            launchAtLogin: launchAtLoginController
        )

        wireEventTriggers()
    }

    public func start() {
        clipboardStore.startMonitoring()
        meetingGlanceStore.startMonitoring()
        micCameraStore.startMonitoring()
        musicControlStore.startMonitoring()
        systemNotificationMonitor.start()
        systemStatsStore.startMonitoring()
        batteryStore.startMonitoring()
        panelController.start()
        menuBarController.start()
    }

    public func stop() {
        clipboardStore.stopMonitoring()
        meetingGlanceStore.stopMonitoring()
        micCameraStore.stopMonitoring()
        focusTimerStore.pause()
        musicControlStore.stopMonitoring()
        systemNotificationMonitor.stop()
        systemStatsStore.stopMonitoring()
        batteryStore.stopMonitoring()
        panelController.stop()
    }

    private func wireEventTriggers() {
        micCameraStore.onCallActivated = { [weak self] kind, deviceName in
            self?.systemNotificationMonitor.handleHardwareCallActivated(kind: kind, deviceName: deviceName)
        }

        focusTimerStore.onTimerCompleted = { [weak self] title, isBreak in
            self?.notificationStore.ingest(
                ILandNotification(
                    appName: "Focus Timer",
                    title: isBreak ? "Break Complete" : "Focus Session Complete",
                    body: "\(title) finished.",
                    kind: .reminder
                )
            )
        }

        meetingGlanceStore.onImminentMeeting = { [weak self] event in
            guard let self, !self.alertedMeetingIDs.contains(event.id) else { return }
            self.alertedMeetingIDs.insert(event.id)
            self.notificationStore.ingest(
                ILandNotification(
                    appName: event.calendarTitle,
                    title: "Starting Soon: \(event.title)",
                    body: event.meetingURL?.host ?? (event.location ?? "Calendar event"),
                    kind: .reminder
                ),
                deduplicationWindowSeconds: 120
            )
        }

        batteryStore.onLowBatteryWarning = { [weak self] percentage in
            self?.notificationStore.ingest(
                ILandNotification(
                    appName: "Battery",
                    title: "Low Battery (\(percentage)%)",
                    body: "Connect your Mac to power.",
                    kind: .reminder
                ),
                deduplicationWindowSeconds: 300
            )
        }
    }
}
