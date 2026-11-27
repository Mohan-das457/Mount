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

        // Register the 5 starter widgets — adding a new widget is a single line here.
        registry.register(QuickNotesWidget(store: quickNotesStore))
        registry.register(MeetingGlanceWidget(store: meetingGlanceStore))
        registry.register(ClipboardHistoryWidget(store: clipboardStore))
        registry.register(MicCameraWidget(store: micCameraStore))
        registry.register(FocusTimerWidget(store: focusTimerStore))

        self.panelController = NotchPanelController(registry: registry, settings: settingsStore)
        self.menuBarController = MenuBarController(panelController: panelController, registry: registry)
    }

    public func start() {
        clipboardStore.startMonitoring()
        meetingGlanceStore.startMonitoring()
        micCameraStore.startMonitoring()
        panelController.start()
        menuBarController.start()
    }

    public func stop() {
        clipboardStore.stopMonitoring()
        meetingGlanceStore.stopMonitoring()
        micCameraStore.stopMonitoring()
        focusTimerStore.pause()
        panelController.stop()
    }
}
