import Foundation
import SwiftUI
import Testing
@testable import ILandCore

@MainActor
private final class DummyWidget: NotchWidgetDefinition {
    let id: WidgetID
    let metadata: WidgetMetadata
    var compactBadge: CompactStatusBadge?

    init(id: WidgetID, title: String, category: WidgetCategory = .quickActions) {
        self.id = id
        self.metadata = WidgetMetadata(
            id: id,
            title: title,
            systemImage: "star",
            category: category,
            summary: "\(title) summary"
        )
    }

    func makeExpandedView(context: WidgetContext) -> some View {
        Text(metadata.title)
    }
}

@MainActor
@Suite("Widget Registry & Switcher")
struct WidgetRegistryTests {
    @Test("Registration, next/previous wraparound, and direction tracking")
    func cyclingAndDirections() {
        let settings = NotchSettingsStore()
        let registry = WidgetRegistry(settings: settings)
        registry.register(DummyWidget(id: "a", title: "A"))
        registry.register(DummyWidget(id: "b", title: "B"))
        registry.register(DummyWidget(id: "c", title: "C"))

        #expect(registry.activeWidget?.id == "a")

        registry.selectNext()
        #expect(registry.activeWidget?.id == "b")
        #expect(registry.lastSwitchDirection == .forward)

        registry.selectNext()
        #expect(registry.activeWidget?.id == "c")

        registry.selectNext()
        #expect(registry.activeWidget?.id == "a")

        registry.selectPrevious()
        #expect(registry.activeWidget?.id == "c")
        #expect(registry.lastSwitchDirection == .backward)

        registry.select("a")
        #expect(registry.activeWidget?.id == "a")
        #expect(registry.lastSwitchDirection == .backward)
    }

    @Test("Disabling active widget falls back to next enabled widget")
    func disableActiveWidgetFallback() {
        let settings = NotchSettingsStore()
        let registry = WidgetRegistry(settings: settings)
        registry.register(DummyWidget(id: "notes", title: "Notes"))
        registry.register(DummyWidget(id: "focus", title: "Focus"))

        registry.select("notes")
        registry.setEnabled(false, for: "notes")

        #expect(registry.enabledWidgets.map(\.id) == ["focus"])
        #expect(registry.activeWidget?.id == "focus")

        registry.setEnabled(false, for: "focus")
        #expect(registry.enabledWidgets.isEmpty)
        #expect(registry.activeWidget == nil)
    }

    @Test("Reordering and JSON persistence round-trip")
    func reorderAndPersist() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("iland-settings-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let settings1 = NotchSettingsStore(storageURL: tempURL)
        let registry1 = WidgetRegistry(settings: settings1)
        registry1.register(DummyWidget(id: "one", title: "One"))
        registry1.register(DummyWidget(id: "two", title: "Two"))
        registry1.register(DummyWidget(id: "three", title: "Three"))

        registry1.moveWidget(id: "three", offset: -2)
        registry1.select("two")
        registry1.setEnabled(false, for: "one")

        let settings2 = NotchSettingsStore(storageURL: tempURL)
        let registry2 = WidgetRegistry(settings: settings2)
        registry2.register(DummyWidget(id: "one", title: "One"))
        registry2.register(DummyWidget(id: "two", title: "Two"))
        registry2.register(DummyWidget(id: "three", title: "Three"))

        #expect(registry2.orderedAllWidgets.map(\.id) == ["three", "one", "two"])
        #expect(registry2.enabledWidgets.map(\.id) == ["three", "two"])
        #expect(registry2.activeWidget?.id == "two")
    }
}
