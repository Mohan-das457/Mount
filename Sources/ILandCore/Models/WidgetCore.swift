import Observation
import SwiftUI

/// Stable identifier for a notch widget.
public typealias WidgetID = String

public enum WidgetCategory: String, CaseIterable, Codable, Sendable {
    case quickActions = "Quick Actions"
    case awareness = "Awareness"
    case focusAndHabits = "Focus & Habits"
    case mediaAndControl = "Media & Control"
}

public struct WidgetMetadata: Hashable, Sendable {
    public let id: WidgetID
    public let title: String
    public let shortTitle: String
    public let systemImage: String
    public let accentColorName: AccentTone
    public let category: WidgetCategory
    public let summary: String

    public init(
        id: WidgetID,
        title: String,
        shortTitle: String? = nil,
        systemImage: String,
        accentColorName: AccentTone = .blue,
        category: WidgetCategory,
        summary: String
    ) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle ?? title
        self.systemImage = systemImage
        self.accentColorName = accentColorName
        self.category = category
        self.summary = summary
    }
}

public enum AccentTone: String, Codable, Sendable {
    case blue
    case amber
    case emerald
    case coral
    case violet

    public var color: Color {
        switch self {
        case .blue: Color(red: 0.35, green: 0.65, blue: 1.0)
        case .amber: Color(red: 1.0, green: 0.72, blue: 0.24)
        case .emerald: Color(red: 0.25, green: 0.85, blue: 0.56)
        case .coral: Color(red: 1.0, green: 0.42, blue: 0.42)
        case .violet: Color(red: 0.70, green: 0.52, blue: 1.0)
        }
    }
}

/// Optional live status displayed in the collapsed notch ears or switcher pill.
public struct CompactStatusBadge: Equatable, Sendable {
    public let text: String
    public let systemImage: String?
    public let tone: AccentTone
    public let isPulsing: Bool

    public init(
        text: String,
        systemImage: String? = nil,
        tone: AccentTone = .blue,
        isPulsing: Bool = false
    ) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
        self.isPulsing = isPulsing
    }
}

/// Runtime context passed into every widget so widgets can trigger expansion,
/// collapse, or request keyboard input cleanly.
@MainActor
public final class WidgetContext {
    public let requestExpand: () -> Void
    public let requestCollapse: () -> Void
    public let requestFocusKeyWindow: () -> Void
    public let setPinned: (Bool) -> Void

    public init(
        requestExpand: @escaping () -> Void = {},
        requestCollapse: @escaping () -> Void = {},
        requestFocusKeyWindow: @escaping () -> Void = {},
        setPinned: @escaping (Bool) -> Void = { _ in }
    ) {
        self.requestExpand = requestExpand
        self.requestCollapse = requestCollapse
        self.requestFocusKeyWindow = requestFocusKeyWindow
        self.setPinned = setPinned
    }
}

/// Conform to this protocol to add a new widget to iland.
/// Only `id`, `metadata`, and `makeExpandedView(context:)` are required.
@MainActor
public protocol NotchWidgetDefinition: AnyObject, Identifiable where ID == WidgetID {
    associatedtype ExpandedBody: View
    associatedtype CompactBody: View

    var id: WidgetID { get }
    var metadata: WidgetMetadata { get }

    /// Compact badge metadata used by the switcher rail and ambient notch bar.
    var compactBadge: CompactStatusBadge? { get }

    @ViewBuilder
    func makeExpandedView(context: WidgetContext) -> ExpandedBody

    @ViewBuilder
    func makeCompactAccessory(context: WidgetContext) -> CompactBody
}

public extension NotchWidgetDefinition {
    var compactBadge: CompactStatusBadge? { nil }

    @ViewBuilder
    func makeCompactAccessory(context: WidgetContext) -> some View {
        EmptyView()
    }
}

/// Type-erased wrapper allowing heterogeneous widgets in `WidgetRegistry` and SwiftUI switchers.
@MainActor
public final class AnyNotchWidget: Identifiable {
    public let id: WidgetID
    public let metadata: WidgetMetadata
    private let _compactBadge: () -> CompactStatusBadge?
    private let _makeExpandedView: (WidgetContext) -> AnyView
    private let _makeCompactAccessory: (WidgetContext) -> AnyView

    public init<W: NotchWidgetDefinition>(_ widget: W) {
        self.id = widget.id
        self.metadata = widget.metadata
        self._compactBadge = { widget.compactBadge }
        self._makeExpandedView = { context in
            AnyView(widget.makeExpandedView(context: context))
        }
        self._makeCompactAccessory = { context in
            AnyView(widget.makeCompactAccessory(context: context))
        }
    }

    public var compactBadge: CompactStatusBadge? {
        _compactBadge()
    }

    public func makeExpandedView(context: WidgetContext) -> AnyView {
        _makeExpandedView(context)
    }

    public func makeCompactAccessory(context: WidgetContext) -> AnyView {
        _makeCompactAccessory(context)
    }
}

public enum SwitchDirection: Sendable {
    case forward
    case backward
}

/// Central registry and state machine powering the widget switcher.
@MainActor
@Observable
public final class WidgetRegistry {
    public private(set) var allWidgets: [AnyNotchWidget] = []
    public private(set) var activeWidgetID: WidgetID?
    public private(set) var lastSwitchDirection: SwitchDirection = .forward

    private let settings: NotchSettingsStore

    public init(settings: NotchSettingsStore) {
        self.settings = settings
    }

    /// Registers a new widget definition. Newly seen widgets are enabled by default
    /// and appended to the user's configured order.
    public func register<W: NotchWidgetDefinition>(_ widget: W) {
        let wrapped = AnyNotchWidget(widget)
        guard !allWidgets.contains(where: { $0.id == wrapped.id }) else { return }
        allWidgets.append(wrapped)
        settings.ensureRegistered(widgetID: wrapped.id)
        ensureValidActiveSelection()
    }

    /// Enabled widgets sorted according to the user's configured order.
    public var enabledWidgets: [AnyNotchWidget] {
        let map = Dictionary(uniqueKeysWithValues: allWidgets.map { ($0.id, $0) })
        return settings.orderedWidgetIDs.compactMap { id in
            guard settings.isEnabled(widgetID: id) else { return nil }
            return map[id]
        }
    }

    /// All registered widgets sorted by the user's configured order (for Settings UI).
    public var orderedAllWidgets: [AnyNotchWidget] {
        let map = Dictionary(uniqueKeysWithValues: allWidgets.map { ($0.id, $0) })
        let ordered = settings.orderedWidgetIDs.compactMap { map[$0] }
        let missing = allWidgets.filter { !settings.orderedWidgetIDs.contains($0.id) }
        return ordered + missing
    }

    public var activeWidget: AnyNotchWidget? {
        let enabled = enabledWidgets
        if let activeWidgetID, let found = enabled.first(where: { $0.id == activeWidgetID }) {
            return found
        }
        return enabled.first
    }

    public var activeIndex: Int? {
        guard let active = activeWidget else { return nil }
        return enabledWidgets.firstIndex(where: { $0.id == active.id })
    }

    public func select(_ id: WidgetID) {
        let enabled = enabledWidgets
        guard let targetIndex = enabled.firstIndex(where: { $0.id == id }) else { return }
        if let currentIndex = activeIndex {
            lastSwitchDirection = targetIndex >= currentIndex ? .forward : .backward
        } else {
            lastSwitchDirection = .forward
        }
        activeWidgetID = id
        settings.lastSelectedWidgetID = id
    }

    public func selectNext() {
        let enabled = enabledWidgets
        guard !enabled.isEmpty else { return }
        lastSwitchDirection = .forward
        guard let currentIndex = activeIndex else {
            select(enabled[0].id)
            return
        }
        let nextIndex = (currentIndex + 1) % enabled.count
        activeWidgetID = enabled[nextIndex].id
        settings.lastSelectedWidgetID = activeWidgetID
    }

    public func selectPrevious() {
        let enabled = enabledWidgets
        guard !enabled.isEmpty else { return }
        lastSwitchDirection = .backward
        guard let currentIndex = activeIndex else {
            select(enabled[0].id)
            return
        }
        let prevIndex = (currentIndex - 1 + enabled.count) % enabled.count
        activeWidgetID = enabled[prevIndex].id
        settings.lastSelectedWidgetID = activeWidgetID
    }

    public func setEnabled(_ enabled: Bool, for id: WidgetID) {
        settings.setEnabled(enabled, for: id)
        ensureValidActiveSelection()
    }

    public func moveWidget(id: WidgetID, offset: Int) {
        settings.moveWidget(id: id, offset: offset)
        ensureValidActiveSelection()
    }

    private func ensureValidActiveSelection() {
        let enabled = enabledWidgets
        if let current = activeWidgetID, enabled.contains(where: { $0.id == current }) {
            return
        }
        if let saved = settings.lastSelectedWidgetID, enabled.contains(where: { $0.id == saved }) {
            activeWidgetID = saved
            return
        }
        activeWidgetID = enabled.first?.id
    }
}
