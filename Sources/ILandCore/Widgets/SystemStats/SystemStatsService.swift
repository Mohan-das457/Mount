import Darwin
import Foundation
import Observation

public enum ThermalLevel: String, Equatable, Sendable {
    case nominal = "Cool"
    case fair = "Warm"
    case serious = "Hot"
    case critical = "Thermal Throttling"

    public var tone: AccentTone {
        switch self {
        case .nominal: .emerald
        case .fair: .amber
        case .serious: .coral
        case .critical: .coral
        }
    }
}

public struct SystemStatsSnapshot: Equatable, Sendable {
    public let cpuPercent: Double
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let downloadBytesPerSec: Double
    public let uploadBytesPerSec: Double
    public let thermal: ThermalLevel
    public let sampledAt: Date

    public init(
        cpuPercent: Double = 0,
        memoryUsedBytes: UInt64 = 0,
        memoryTotalBytes: UInt64 = 1,
        downloadBytesPerSec: Double = 0,
        uploadBytesPerSec: Double = 0,
        thermal: ThermalLevel = .nominal,
        sampledAt: Date = Date()
    ) {
        self.cpuPercent = max(0, min(100, cpuPercent))
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = max(1, memoryTotalBytes)
        self.downloadBytesPerSec = max(0, downloadBytesPerSec)
        self.uploadBytesPerSec = max(0, uploadBytesPerSec)
        self.thermal = thermal
        self.sampledAt = sampledAt
    }

    public var memoryFraction: Double {
        max(0, min(1, Double(memoryUsedBytes) / Double(memoryTotalBytes)))
    }

    public var memoryPercent: Int {
        Int((memoryFraction * 100).rounded())
    }

    public var formattedMemorySummary: String {
        let usedGB = Double(memoryUsedBytes) / 1_073_741_824
        let totalGB = Double(memoryTotalBytes) / 1_073_741_824
        return String(format: "%.1f / %.0f GB", usedGB, totalGB)
    }

    public static func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0f KB/s", bytesPerSec / 1024)
        } else {
            return String(format: "%.0f B/s", max(0, bytesPerSec))
        }
    }
}

@MainActor
public protocol SystemStatsProviding: AnyObject {
    func sample(at now: Date) -> SystemStatsSnapshot
}

@MainActor
public final class MacSystemStatsProvider: SystemStatsProviding {
    private var previousCPUTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var previousNetSample: (rx: UInt64, tx: UInt64, date: Date)?

    public init() {}

    public func sample(at now: Date = Date()) -> SystemStatsSnapshot {
        let cpu = readCPUPercent()
        let mem = readMemoryUsage()
        let net = readNetworkRates(at: now)
        let thermal = readThermalLevel()

        return SystemStatsSnapshot(
            cpuPercent: cpu,
            memoryUsedBytes: mem.used,
            memoryTotalBytes: mem.total,
            downloadBytesPerSec: net.down,
            uploadBytesPerSec: net.up,
            thermal: thermal,
            sampledAt: now
        )
    }

    private func readCPUPercent() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard result == KERN_SUCCESS, let cpuInfo else { return 0 }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        var nice: UInt64 = 0

        let stride = Int(CPU_STATE_MAX)
        for cpu in 0..<Int(numCPUs) {
            let base = cpu * stride
            user &+= UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_USER)]))
            system &+= UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_SYSTEM)]))
            idle &+= UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_IDLE)]))
            nice &+= UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_NICE)]))
        }

        defer {
            previousCPUTicks = (user, system, idle, nice)
        }

        guard let prev = previousCPUTicks else { return 0 }
        let dUser = user >= prev.user ? user - prev.user : 0
        let dSys = system >= prev.system ? system - prev.system : 0
        let dIdle = idle >= prev.idle ? idle - prev.idle : 0
        let dNice = nice >= prev.nice ? nice - prev.nice : 0
        let total = dUser + dSys + dIdle + dNice
        guard total > 0 else { return 0 }
        return (Double(dUser + dSys + dNice) / Double(total)) * 100.0
    }

    private func readMemoryUsage() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return (0, total)
        }

        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        let p = UInt64(pageSize)
        // Match Activity Monitor style: active + wired + compressed pages
        let used = (UInt64(vmStats.active_count)
            + UInt64(vmStats.wire_count)
            + UInt64(vmStats.compressor_page_count)) * p
        return (min(used, total), total)
    }

    private func readNetworkRates(at now: Date) -> (down: Double, up: Double) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return (0, 0)
        }
        defer { freeifaddrs(firstAddr) }

        var rxTotal: UInt64 = 0
        var txTotal: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = cursor {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let dataPtr = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                rxTotal &+= UInt64(dataPtr.pointee.ifi_ibytes)
                txTotal &+= UInt64(dataPtr.pointee.ifi_obytes)
            }
            cursor = current.pointee.ifa_next
        }

        defer {
            previousNetSample = (rxTotal, txTotal, now)
        }

        guard let prev = previousNetSample else { return (0, 0) }
        let dt = now.timeIntervalSince(prev.date)
        guard dt > 0.05 else { return (0, 0) }
        let drx = rxTotal >= prev.rx ? rxTotal - prev.rx : 0
        let dtx = txTotal >= prev.tx ? txTotal - prev.tx : 0
        return (Double(drx) / dt, Double(dtx) / dt)
    }

    private func readThermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .nominal
        }
    }
}

@MainActor
@Observable
public final class SystemStatsStore {
    public private(set) var snapshot: SystemStatsSnapshot
    public var pinBadgeToNotch: Bool = false

    private let provider: SystemStatsProviding
    private var refreshTask: Task<Void, Never>?

    public init(provider: SystemStatsProviding = MacSystemStatsProvider()) {
        self.provider = provider
        self.snapshot = provider.sample(at: Date())
    }

    public func startMonitoring() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    public func stopMonitoring() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    public func refresh(at now: Date = Date()) {
        snapshot = provider.sample(at: now)
    }

    public var compactBadge: CompactStatusBadge? {
        if pinBadgeToNotch || snapshot.cpuPercent >= 75 || snapshot.thermal == .serious || snapshot.thermal == .critical {
            let cpu = Int(snapshot.cpuPercent.rounded())
            let tone: AccentTone = cpu >= 75 || snapshot.thermal == .serious || snapshot.thermal == .critical
                ? .coral
                : .blue
            return CompactStatusBadge(
                text: "\(cpu)%",
                systemImage: "cpu",
                tone: tone,
                isPulsing: cpu >= 85
            )
        }
        return nil
    }
}
