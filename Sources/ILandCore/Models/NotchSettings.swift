import Foundation
import Observation

/// Persists user preferences for widget order, visibility, and notch interactions.
@MainActor
@Observable
public final class NotchSettingsStore {
    public struct State: Codable, Equatable, Sendable {
        public var orderedWidgetIDs: [WidgetID] = []
        public var disabledWidgetIDs: Set<WidgetID> = []
        public var lastSelectedWidgetID: WidgetID?
        public var expandOnHover: Bool = true
        public var collapseDelaySeconds: Double = 0.45
        public var showAmbientStatusInNotch: Bool = true
        public var rgbGlowEnabled: Bool = true

        public init() {}

        enum CodingKeys: String, CodingKey {
            case orderedWidgetIDs
            case disabledWidgetIDs
            case lastSelectedWidgetID
            case expandOnHover
            case collapseDelaySeconds
            case showAmbientStatusInNotch
            case rgbGlowEnabled
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            orderedWidgetIDs = try container.decodeIfPresent([WidgetID].self, forKey: .orderedWidgetIDs) ?? []
            disabledWidgetIDs = try container.decodeIfPresent(Set<WidgetID>.self, forKey: .disabledWidgetIDs) ?? []
            lastSelectedWidgetID = try container.decodeIfPresent(WidgetID.self, forKey: .lastSelectedWidgetID)
            expandOnHover = try container.decodeIfPresent(Bool.self, forKey: .expandOnHover) ?? true
            collapseDelaySeconds = try container.decodeIfPresent(Double.self, forKey: .collapseDelaySeconds) ?? 0.45
            showAmbientStatusInNotch = try container.decodeIfPresent(Bool.self, forKey: .showAmbientStatusInNotch) ?? true
            rgbGlowEnabled = try container.decodeIfPresent(Bool.self, forKey: .rgbGlowEnabled) ?? true
        }
    }

    public var state: State {
        didSet { persist() }
    }

    private let storageURL: URL?

    public init(storageURL: URL? = nil) {
        self.storageURL = storageURL
        if let storageURL,
           let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(State.self, from: data) {
            self.state = decoded
        } else {
            self.state = State()
        }
    }

    public var orderedWidgetIDs: [WidgetID] {
        state.orderedWidgetIDs
    }

    public var lastSelectedWidgetID: WidgetID? {
        get { state.lastSelectedWidgetID }
        set { state.lastSelectedWidgetID = newValue }
    }

    public var expandOnHover: Bool {
        get { state.expandOnHover }
        set { state.expandOnHover = newValue }
    }

    public var collapseDelaySeconds: Double {
        get { state.collapseDelaySeconds }
        set { state.collapseDelaySeconds = max(0.15, min(2.0, newValue)) }
    }

    public var showAmbientStatusInNotch: Bool {
        get { state.showAmbientStatusInNotch }
        set { state.showAmbientStatusInNotch = newValue }
    }

    public var rgbGlowEnabled: Bool {
        get { state.rgbGlowEnabled }
        set { state.rgbGlowEnabled = newValue }
    }

    public func isEnabled(widgetID: WidgetID) -> Bool {
        !state.disabledWidgetIDs.contains(widgetID)
    }

    public func ensureRegistered(widgetID: WidgetID) {
        if !state.orderedWidgetIDs.contains(widgetID) {
            state.orderedWidgetIDs.append(widgetID)
        }
    }

    public func setEnabled(_ enabled: Bool, for widgetID: WidgetID) {
        if enabled {
            state.disabledWidgetIDs.remove(widgetID)
        } else {
            // Keep at least one widget active if possible or allow empty gracefully
            state.disabledWidgetIDs.insert(widgetID)
        }
    }

    public func moveWidget(id: WidgetID, offset: Int) {
        guard let index = state.orderedWidgetIDs.firstIndex(of: id) else { return }
        let target = max(0, min(state.orderedWidgetIDs.count - 1, index + offset))
        guard target != index else { return }
        var updated = state.orderedWidgetIDs
        let item = updated.remove(at: index)
        updated.insert(item, at: target)
        state.orderedWidgetIDs = updated
    }

    private func persist() {
        guard let storageURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
