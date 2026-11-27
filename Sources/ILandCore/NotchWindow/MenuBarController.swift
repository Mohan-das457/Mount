import AppKit

/// Menu bar status item providing quick access to toggle, switch widgets,
/// pin the notch open, or quit iland.
@MainActor
public final class MenuBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let panelController: NotchPanelController
    private let registry: WidgetRegistry
    private let launchAtLogin: LaunchAtLoginController?

    public init(
        panelController: NotchPanelController,
        registry: WidgetRegistry,
        launchAtLogin: LaunchAtLoginController? = nil
    ) {
        self.panelController = panelController
        self.registry = registry
        self.launchAtLogin = launchAtLogin
        super.init()
    }

    public func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "iland")
            button.imagePosition = .imageOnly
            button.toolTip = "iland Notch Switcher (⌥Space)"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        populate(menu)
    }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggleItem = NSMenuItem(
            title: panelController.isExpanded ? "Collapse Notch (⌥Space)" : "Expand Notch (⌥Space)",
            action: #selector(toggleNotch),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let pinItem = NSMenuItem(
            title: panelController.isPinned ? "Unpin Notch" : "Pin Notch Open",
            action: #selector(togglePin),
            keyEquivalent: ""
        )
        pinItem.target = self
        menu.addItem(pinItem)

        menu.addItem(.separator())

        let widgetsHeader = NSMenuItem(title: "Switch Widget", action: nil, keyEquivalent: "")
        widgetsHeader.isEnabled = false
        menu.addItem(widgetsHeader)

        for (index, widget) in registry.enabledWidgets.enumerated() {
            let item = NSMenuItem(
                title: widget.metadata.title,
                action: #selector(selectWidget(_:)),
                keyEquivalent: index < 9 ? "\(index + 1)" : ""
            )
            item.target = self
            item.representedObject = widget.id
            item.state = (registry.activeWidget?.id == widget.id) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Widget Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        if let launchAtLogin {
            launchAtLogin.refresh()
            let launchItem = NSMenuItem(
                title: launchAtLogin.requiresApproval
                    ? "Launch at Login (Approval Needed…)"
                    : "Launch at Login",
                action: #selector(toggleLaunchAtLogin),
                keyEquivalent: ""
            )
            launchItem.target = self
            launchItem.isEnabled = launchAtLogin.isSupported
            launchItem.state = launchAtLogin.isEnabled ? .on : .off
            menu.addItem(launchItem)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit iland",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleNotch() {
        panelController.toggleExpanded()
    }

    @objc private func togglePin() {
        panelController.togglePinned()
    }

    @objc private func selectWidget(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? WidgetID else { return }
        registry.select(id)
        panelController.expand(focusKeyWindow: true)
    }

    @objc private func openSettings() {
        panelController.isShowingSettings = true
        panelController.expand(focusKeyWindow: true)
    }

    @objc private func toggleLaunchAtLogin() {
        guard let launchAtLogin else { return }
        if launchAtLogin.requiresApproval {
            launchAtLogin.openLoginItemsSettings()
        } else {
            launchAtLogin.toggle()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
