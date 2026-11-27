import Foundation
import Observation
import ServiceManagement

public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case disabled
    case requiresApproval
    case unsupported
}

@MainActor
public protocol LaunchAtLoginProviding: AnyObject {
    var isSupported: Bool { get }
    func currentStatus() -> LaunchAtLoginStatus
    func setEnabled(_ enabled: Bool) throws
    func openSystemSettings()
}

@MainActor
public final class MainAppLaunchAtLoginService: LaunchAtLoginProviding {
    public init() {}

    public var isSupported: Bool {
        AppEnvironment.isBundledApp
    }

    public func currentStatus() -> LaunchAtLoginStatus {
        guard isSupported else { return .unsupported }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        guard isSupported else { return }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

@MainActor
@Observable
public final class LaunchAtLoginController {
    public private(set) var status: LaunchAtLoginStatus = .disabled
    public private(set) var lastError: String?

    private let service: LaunchAtLoginProviding

    public var isSupported: Bool { service.isSupported }
    public var isEnabled: Bool { status == .enabled }
    public var requiresApproval: Bool { status == .requiresApproval }

    public init(service: LaunchAtLoginProviding = MainAppLaunchAtLoginService()) {
        self.service = service
        refresh()
    }

    public func refresh() {
        status = service.currentStatus()
    }

    public func setEnabled(_ enabled: Bool) {
        lastError = nil
        guard isSupported else {
            status = .unsupported
            return
        }
        do {
            try service.setEnabled(enabled)
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    public func toggle() {
        setEnabled(!isEnabled)
    }

    public func openLoginItemsSettings() {
        service.openSystemSettings()
    }
}
