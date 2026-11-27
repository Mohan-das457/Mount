import Foundation
import IOKit.ps
import Observation

public enum PowerSourceKind: Equatable, Sendable {
    case battery
    case acPower
    case desktopAC
}

public struct BatterySnapshot: Equatable, Sendable {
    public let hasBattery: Bool
    public let percentage: Int
    public let isCharging: Bool
    public let isCharged: Bool
    public let powerSource: PowerSourceKind
    public let minutesRemaining: Int?
    public let isLowPowerMode: Bool

    public init(
        hasBattery: Bool = true,
        percentage: Int = 100,
        isCharging: Bool = false,
        isCharged: Bool = true,
        powerSource: PowerSourceKind = .acPower,
        minutesRemaining: Int? = nil,
        isLowPowerMode: Bool = false
    ) {
        self.hasBattery = hasBattery
        self.percentage = max(0, min(100, percentage))
        self.isCharging = isCharging
        self.isCharged = isCharged
        self.powerSource = powerSource
        self.minutesRemaining = minutesRemaining
        self.isLowPowerMode = isLowPowerMode
    }

    public var isLowBattery: Bool {
        hasBattery && powerSource == .battery && percentage <= 20
    }

    public var statusDescription: String {
        if !hasBattery {
            return "Connected to AC Power"
        }
        if isCharging {
            if let mins = minutesRemaining, mins > 0 {
                return "Charging • \(Self.formatDuration(minutes: mins)) to full"
            }
            return "Charging"
        }
        if powerSource == .acPower {
            return isCharged ? "Fully Charged • AC" : "On AC Power"
        }
        if let mins = minutesRemaining, mins > 0 {
            return "\(Self.formatDuration(minutes: mins)) remaining"
        }
        return "On Battery"
    }

    public static func formatDuration(minutes: Int) -> String {
        let clamped = max(0, minutes)
        let h = clamped / 60
        let m = clamped % 60
        if h > 0 {
            return "\(h)h \(m)m"
        }
        return "\(m)m"
    }
}

@MainActor
public protocol BatteryProviding: AnyObject {
    func currentSnapshot() -> BatterySnapshot
}

@MainActor
public final class IOKitBatteryProvider: BatteryProviding {
    public init() {}

    public func currentSnapshot() -> BatterySnapshot {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return BatterySnapshot(
                hasBattery: false,
                percentage: 100,
                isCharging: false,
                isCharged: true,
                powerSource: .desktopAC,
                minutesRemaining: nil,
                isLowPowerMode: lowPower
            )
        }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey] as? String
            if let type, type != kIOPSInternalBatteryType { continue }

            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCap = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
            let pct = Int(((Double(current) / Double(maxCap)) * 100.0).rounded())

            let powerState = desc[kIOPSPowerSourceStateKey] as? String
            let onAC = powerState == kIOPSACPowerValue
            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let isCharged = (desc[kIOPSIsChargedKey] as? Bool) ?? (onAC && pct >= 100)

            let rawMinutes: Int?
            if isCharging {
                let ttf = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
                rawMinutes = ttf > 0 ? ttf : nil
            } else if !onAC {
                let tte = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
                rawMinutes = tte > 0 ? tte : nil
            } else {
                rawMinutes = nil
            }

            return BatterySnapshot(
                hasBattery: true,
                percentage: pct,
                isCharging: isCharging,
                isCharged: isCharged,
                powerSource: onAC ? .acPower : .battery,
                minutesRemaining: rawMinutes,
                isLowPowerMode: lowPower
            )
        }

        return BatterySnapshot(
            hasBattery: false,
            percentage: 100,
            isCharging: false,
            isCharged: true,
            powerSource: .desktopAC,
            minutesRemaining: nil,
            isLowPowerMode: lowPower
        )
    }
}

@MainActor
@Observable
public final class BatteryStore {
    public private(set) var snapshot: BatterySnapshot
    public var onLowBatteryWarning: ((_ percentage: Int) -> Void)?

    private let provider: BatteryProviding
    private var monitorTask: Task<Void, Never>?
    private var didWarnForCurrentDischarge = false

    public init(provider: BatteryProviding = IOKitBatteryProvider()) {
        self.provider = provider
        self.snapshot = provider.currentSnapshot()
    }

    public func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    public func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    public func refresh() {
        let next = provider.currentSnapshot()
        snapshot = next

        if next.powerSource == .acPower || next.isCharging || next.percentage > 25 {
            didWarnForCurrentDischarge = false
        } else if next.isLowBattery && !didWarnForCurrentDischarge {
            didWarnForCurrentDischarge = true
            onLowBatteryWarning?(next.percentage)
        }
    }

    public var compactBadge: CompactStatusBadge? {
        guard snapshot.hasBattery else { return nil }
        if snapshot.isCharging {
            return CompactStatusBadge(
                text: "\(snapshot.percentage)%",
                systemImage: "bolt.fill",
                tone: .emerald,
                isPulsing: false
            )
        }
        if snapshot.isLowBattery {
            return CompactStatusBadge(
                text: "\(snapshot.percentage)%",
                systemImage: "battery.25percent",
                tone: .coral,
                isPulsing: true
            )
        }
        return nil
    }
}
