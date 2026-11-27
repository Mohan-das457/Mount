import AppKit
import Carbon
import Observation
import SwiftUI

/// Non-activating floating borderless panel that hosts the notch UI over the menu bar.
@MainActor
public final class NotchOverlayPanel: NSPanel {
    public var allowKeyFocus: Bool = false

    public override var canBecomeKey: Bool { allowKeyFocus }
    public override var canBecomeMain: Bool { false }
}

/// Manages the notch `NSPanel`, hover/dwell detection, auto-collapse,
/// trackpad horizontal scroll widget switching, and global shortcut (`⌥Space`).
@MainActor
@Observable
public final class NotchPanelController {
    public private(set) var isExpanded: Bool = false
    public var isPinned: Bool = false
    public var isShowingSettings: Bool = false
    public private(set) var geometry: NotchGeometry

    public let registry: WidgetRegistry
    public let settings: NotchSettingsStore
    public var notificationStore: NotificationStore?
    public var launchAtLogin: LaunchAtLoginController?

    private var panel: NotchOverlayPanel?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandlerRef: EventHandlerRef?
    private var hotKeyObserver: NSObjectProtocol?

    private var hoverOpenTask: Task<Void, Never>?
    private var hoverCloseTask: Task<Void, Never>?
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollSwitchAt: Date = .distantPast

    private var hasInstalledMonitors = false

    public init(
        registry: WidgetRegistry,
        settings: NotchSettingsStore,
        notificationStore: NotificationStore? = nil,
        launchAtLogin: LaunchAtLoginController? = nil
    ) {
        self.registry = registry
        self.settings = settings
        self.notificationStore = notificationStore
        self.launchAtLogin = launchAtLogin
        let initialScreen = NotchPanelController.preferredScreen()
        if let initialScreen {
            self.geometry = NotchGeometry.from(screen: initialScreen)
        } else {
            self.geometry = NotchGeometry(
                screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                hasPhysicalNotch: false,
                hardwareNotchSize: CGSize(width: 176, height: 30),
                collapsedSize: CGSize(width: 210, height: 34)
            )
        }
    }

    public func start() {
        refreshGeometry()
        createPanelIfNeeded()
        installMonitorsIfNeeded()
        registerGlobalHotKey()
    }

    public func stop() {
        hoverOpenTask?.cancel()
        hoverCloseTask?.cancel()
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let localScrollMonitor { NSEvent.removeMonitor(localScrollMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let hotKeyObserver { NotificationCenter.default.removeObserver(hotKeyObserver) }
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let hotKeyHandlerRef { RemoveEventHandler(hotKeyHandlerRef) }
        globalMouseMonitor = nil
        localMouseMonitor = nil
        localKeyMonitor = nil
        localScrollMonitor = nil
        screenObserver = nil
        hotKeyObserver = nil
        hotKeyRef = nil
        hotKeyHandlerRef = nil
        hasInstalledMonitors = false
    }

    public func expand(focusKeyWindow: Bool = false) {
        hoverCloseTask?.cancel()
        if !isExpanded {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                isExpanded = true
            }
        }
        panel?.allowKeyFocus = true
        panel?.ignoresMouseEvents = false
        panel?.orderFrontRegardless()
        if focusKeyWindow {
            requestFocusKeyWindow()
        }
    }

    public func collapse(force: Bool = false) {
        if isPinned && !force { return }
        hoverOpenTask?.cancel()
        hoverCloseTask?.cancel()
        if force {
            isPinned = false
        }
        isShowingSettings = false
        if isExpanded {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                isExpanded = false
            }
        }
        panel?.allowKeyFocus = false
        updateMousePassthrough(for: NSEvent.mouseLocation)
    }

    public func toggleExpanded() {
        if isExpanded {
            collapse(force: true)
        } else {
            expand(focusKeyWindow: true)
        }
    }

    public func togglePinned() {
        isPinned.toggle()
        if isPinned && !isExpanded {
            expand()
        }
    }

    public func requestFocusKeyWindow() {
        guard let panel else { return }
        panel.allowKeyFocus = true
        NSApp.activate(ignoringOtherApps: false)
        panel.makeKeyAndOrderFront(nil)
    }

    public func refreshGeometry() {
        guard let screen = NotchPanelController.preferredScreen() else { return }
        let badges = activeBadgesPresent()
        let next = NotchGeometry.from(
            screen: screen,
            hasLeftBadge: badges.left,
            hasRightBadge: badges.right
        )
        geometry = next
        if let panel, panel.frame != next.panelFrame {
            panel.setFrame(next.panelFrame, display: true)
        }
    }

    private func activeBadgesPresent() -> (left: Bool, right: Bool) {
        let badges = AmbientBadgeLayout.badges(
            from: registry,
            showAmbient: settings.showAmbientStatusInNotch,
            isNotificationGlowing: notificationStore?.isGlowing ?? false
        )
        return (badges.left != nil, badges.right != nil)
    }

    private static func preferredScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func createPanelIfNeeded() {
        guard panel == nil else { return }
        let panel = NotchOverlayPanel(
            contentRect: geometry.panelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .mainMenu + 3
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true

        let context = WidgetContext(
            requestExpand: { [weak self] in self?.expand() },
            requestCollapse: { [weak self] in self?.collapse(force: true) },
            requestFocusKeyWindow: { [weak self] in self?.requestFocusKeyWindow() },
            setPinned: { [weak self] pinned in self?.isPinned = pinned }
        )

        let rootView = NotchShellView(
            controller: self,
            registry: registry,
            settings: settings,
            widgetContext: context,
            notificationStore: notificationStore,
            launchAtLogin: launchAtLogin
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func installMonitorsIfNeeded() {
        guard !hasInstalledMonitors else { return }
        hasInstalledMonitors = true

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor in
                self?.handlePointerMoved(at: NSEvent.mouseLocation)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.handlePointerMoved(at: NSEvent.mouseLocation)
            }
            return event
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            guard let self else { return event }
            if self.handleScrollWheel(event) {
                return nil
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            if self.handleLocalKeyDown(event) {
                return nil
            }
            return event
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshGeometry()
            }
        }
    }

    private func handlePointerMoved(at screenPoint: CGPoint) {
        updateMousePassthrough(for: screenPoint)

        if isExpanded {
            let expandedRect = geometry.expandedScreenRect.insetBy(dx: -16, dy: -16)
            if expandedRect.contains(screenPoint) {
                hoverCloseTask?.cancel()
            } else if !isPinned {
                scheduleCollapseIfNeeded()
            }
        } else {
            if geometry.collapsedTriggerRect.contains(screenPoint) {
                if settings.expandOnHover {
                    scheduleExpandIfNeeded()
                }
            } else {
                hoverOpenTask?.cancel()
            }
        }
    }

    private func updateMousePassthrough(for screenPoint: CGPoint) {
        guard let panel else { return }
        if isExpanded {
            panel.ignoresMouseEvents = false
        } else {
            panel.ignoresMouseEvents = !geometry.collapsedTriggerRect.contains(screenPoint)
        }
    }

    private func scheduleExpandIfNeeded() {
        guard hoverOpenTask == nil else { return }
        hoverOpenTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, let self else { return }
            self.hoverOpenTask = nil
            if self.geometry.collapsedTriggerRect.contains(NSEvent.mouseLocation) {
                self.expand()
            }
        }
    }

    private func scheduleCollapseIfNeeded() {
        guard hoverCloseTask == nil else { return }
        let delay = settings.collapseDelaySeconds
        hoverCloseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.hoverCloseTask = nil
            let expandedRect = self.geometry.expandedScreenRect.insetBy(dx: -16, dy: -16)
            if !expandedRect.contains(NSEvent.mouseLocation) && !self.isPinned {
                self.collapse()
            }
        }
    }

    private func handleScrollWheel(_ event: NSEvent) -> Bool {
        guard isExpanded, !isShowingSettings else { return false }
        let pointer = NSEvent.mouseLocation
        // Allow natural horizontal two-finger swipe on the top switcher area
        let topBarRect = CGRect(
            x: geometry.expandedScreenRect.minX,
            y: geometry.expandedScreenRect.maxY - 64,
            width: geometry.expandedScreenRect.width,
            height: 64
        )
        guard topBarRect.contains(pointer) else { return false }

        let dx = event.scrollingDeltaX
        guard abs(dx) > abs(event.scrollingDeltaY) else { return false }
        let now = Date()
        guard now.timeIntervalSince(lastScrollSwitchAt) > 0.28 else { return true }

        scrollAccumulator += dx
        if scrollAccumulator <= -28 {
            scrollAccumulator = 0
            lastScrollSwitchAt = now
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                registry.selectNext()
            }
            return true
        } else if scrollAccumulator >= 28 {
            scrollAccumulator = 0
            lastScrollSwitchAt = now
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                registry.selectPrevious()
            }
            return true
        }
        return false
    }

    private func handleLocalKeyDown(_ event: NSEvent) -> Bool {
        guard isExpanded else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Escape collapses the notch (and clears first responder)
        if event.keyCode == 53 {
            collapse(force: true)
            return true
        }

        // Cmd+[ or Cmd+Left -> previous widget; Cmd+] or Cmd+Right -> next widget
        if flags == .command {
            if event.charactersIgnoringModifiers == "[" || event.keyCode == 123 {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    registry.selectPrevious()
                }
                return true
            }
            if event.charactersIgnoringModifiers == "]" || event.keyCode == 124 {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    registry.selectNext()
                }
                return true
            }
            // Cmd+1..9 jumps directly to enabled widget index
            if let chars = event.charactersIgnoringModifiers,
               let num = Int(chars), num >= 1, num <= 9 {
                let enabled = registry.enabledWidgets
                if num - 1 < enabled.count {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        registry.select(enabled[num - 1].id)
                    }
                    return true
                }
            }
        }
        return false
    }

    private func registerGlobalHotKey() {
        // Option + Space toggles the notch from anywhere without Accessibility permissions
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let hotKeyID = EventHotKeyID(signature: 0x494C_4E44, id: 1) // 'ILND'

        let notificationName = Notification.Name("ILandGlobalHotKeyPressed")
        hotKeyObserver = NotificationCenter.default.addObserver(
            forName: notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.toggleExpanded()
            }
        }

        var handlerRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                NotificationCenter.default.post(name: Notification.Name("ILandGlobalHotKeyPressed"), object: nil)
                return noErr
            },
            1,
            &eventType,
            nil,
            &handlerRef
        )
        if status == noErr {
            self.hotKeyHandlerRef = handlerRef
        }

        var keyRef: EventHotKeyRef?
        let regStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &keyRef
        )
        if regStatus == noErr {
            self.hotKeyRef = keyRef
        }
    }
}
