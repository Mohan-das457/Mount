import CoreAudio
import CoreMediaIO
import Foundation
import Observation

public enum HardwareDeviceKind: String, Codable, Sendable {
    case microphone
    case camera
}

public struct HardwareDeviceSnapshot: Equatable, Sendable {
    public let id: String
    public let name: String
    public let kind: HardwareDeviceKind
    public let isRunning: Bool
    public let isMuted: Bool?

    public init(
        id: String,
        name: String,
        kind: HardwareDeviceKind,
        isRunning: Bool,
        isMuted: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isRunning = isRunning
        self.isMuted = isMuted
    }
}

public struct HardwareActivitySnapshot: Equatable, Sendable {
    public let microphones: [HardwareDeviceSnapshot]
    public let cameras: [HardwareDeviceSnapshot]
    public let defaultInputDeviceName: String?
    public let isDefaultInputMuted: Bool?
    public let canToggleDefaultInputMute: Bool

    public init(
        microphones: [HardwareDeviceSnapshot],
        cameras: [HardwareDeviceSnapshot],
        defaultInputDeviceName: String? = nil,
        isDefaultInputMuted: Bool? = nil,
        canToggleDefaultInputMute: Bool = false
    ) {
        self.microphones = microphones
        self.cameras = cameras
        self.defaultInputDeviceName = defaultInputDeviceName
        self.isDefaultInputMuted = isDefaultInputMuted
        self.canToggleDefaultInputMute = canToggleDefaultInputMute
    }

    public var activeMicrophones: [HardwareDeviceSnapshot] {
        microphones.filter(\.isRunning)
    }

    public var activeCameras: [HardwareDeviceSnapshot] {
        cameras.filter(\.isRunning)
    }

    public var isMicActive: Bool { !activeMicrophones.isEmpty }
    public var isCameraActive: Bool { !activeCameras.isEmpty }
}

public struct HardwareActivityLogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let kind: HardwareDeviceKind
    public let isActive: Bool
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        message: String,
        kind: HardwareDeviceKind,
        isActive: Bool,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.message = message
        self.kind = kind
        self.isActive = isActive
        self.timestamp = timestamp
    }
}

@MainActor
public protocol HardwareActivityProviding: AnyObject {
    func currentSnapshot() -> HardwareActivitySnapshot
    func setDefaultInputMuted(_ muted: Bool) -> Bool
}

@MainActor
public final class MacHardwareActivityProvider: HardwareActivityProviding {
    public init() {}

    public func currentSnapshot() -> HardwareActivitySnapshot {
        let mics = queryAudioInputDevices()
        let cameras = queryCameraDevices()
        let defaultInput = queryDefaultInputInfo()

        return HardwareActivitySnapshot(
            microphones: mics,
            cameras: cameras,
            defaultInputDeviceName: defaultInput.name,
            isDefaultInputMuted: defaultInput.isMuted,
            canToggleDefaultInputMute: defaultInput.canSetMute
        )
    }

    public func setDefaultInputMuted(_ muted: Bool) -> Bool {
        guard let deviceID = defaultInputDeviceID() else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr,
              isSettable.boolValue else {
            return false
        }
        var value: UInt32 = muted ? 1 : 0
        let status = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        )
        return status == noErr
    }

    private func defaultInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }

    private func queryDefaultInputInfo() -> (name: String?, isMuted: Bool?, canSetMute: Bool) {
        guard let deviceID = defaultInputDeviceID() else {
            return (nil, nil, false)
        }
        let name = audioDeviceName(deviceID)
        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutedVal: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let hasMute = AudioObjectHasProperty(deviceID, &muteAddress)
        var isMuted: Bool?
        if hasMute && AudioObjectGetPropertyData(deviceID, &muteAddress, 0, nil, &size, &mutedVal) == noErr {
            isMuted = mutedVal != 0
        }
        var settable: DarwinBoolean = false
        let canSet = hasMute
            && AudioObjectIsPropertySettable(deviceID, &muteAddress, &settable) == noErr
            && settable.boolValue
        return (name, isMuted, canSet)
    }

    private func queryAudioInputDevices() -> [HardwareDeviceSnapshot] {
        var devicesAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddr,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddr,
            0,
            nil,
            &dataSize,
            &deviceIDs
        ) == noErr else {
            return []
        }

        return deviceIDs.compactMap { deviceID in
            var inputStreamsAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(deviceID, &inputStreamsAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                return nil
            }

            var runningAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            _ = AudioObjectGetPropertyData(deviceID, &runningAddr, 0, nil, &runningSize, &running)

            let name = audioDeviceName(deviceID) ?? "Microphone"
            return HardwareDeviceSnapshot(
                id: "audio-\(deviceID)",
                name: name,
                kind: .microphone,
                isRunning: running != 0
            )
        }
    }

    private func audioDeviceName(_ deviceID: AudioDeviceID) -> String? {
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &nameAddr, 0, nil, &size, &cfName) == noErr else {
            return nil
        }
        return cfName?.takeRetainedValue() as String?
    }

    private func queryCameraDevices() -> [HardwareDeviceSnapshot] {
        var devicesAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        var usedSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &devicesAddr,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var deviceIDs = [CMIODeviceID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &devicesAddr,
            0,
            nil,
            dataSize,
            &usedSize,
            &deviceIDs
        ) == noErr else {
            return []
        }

        return deviceIDs.compactMap { deviceID in
            var runningAddr = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var running: UInt32 = 0
            var used: UInt32 = 0
            _ = CMIOObjectGetPropertyData(
                deviceID,
                &runningAddr,
                0,
                nil,
                UInt32(MemoryLayout<UInt32>.size),
                &used,
                &running
            )

            let name = cameraDeviceName(deviceID) ?? "Camera"
            return HardwareDeviceSnapshot(
                id: "camera-\(deviceID)",
                name: name,
                kind: .camera,
                isRunning: running != 0
            )
        }
    }

    private func cameraDeviceName(_ deviceID: CMIODeviceID) -> String? {
        var nameAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOObjectPropertyName),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var cfName: Unmanaged<CFString>?
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(
            deviceID,
            &nameAddr,
            0,
            nil,
            UInt32(MemoryLayout<Unmanaged<CFString>?>.size),
            &used,
            &cfName
        ) == noErr else {
            return nil
        }
        return cfName?.takeRetainedValue() as String?
    }
}

@MainActor
@Observable
public final class MicCameraStore {
    public private(set) var snapshot: HardwareActivitySnapshot
    public private(set) var history: [HardwareActivityLogEntry] = []

    private let provider: HardwareActivityProviding
    private var monitorTask: Task<Void, Never>?
    public var onCallActivated: ((_ kind: HardwareDeviceKind, _ deviceName: String) -> Void)?

    public init(provider: HardwareActivityProviding = MacHardwareActivityProvider()) {
        self.provider = provider
        self.snapshot = provider.currentSnapshot()
    }

    public func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    public func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    public func refresh(at now: Date = Date()) {
        let previous = snapshot
        let next = provider.currentSnapshot()
        snapshot = next

        if previous.isMicActive != next.isMicActive {
            let device = next.activeMicrophones.first?.name ?? previous.activeMicrophones.first?.name ?? "Microphone"
            appendLog(
                message: next.isMicActive ? "\(device) active" : "\(device) stopped",
                kind: .microphone,
                isActive: next.isMicActive,
                timestamp: now
            )
            if next.isMicActive {
                onCallActivated?(.microphone, device)
            }
        }
        if previous.isCameraActive != next.isCameraActive {
            let device = next.activeCameras.first?.name ?? previous.activeCameras.first?.name ?? "Camera"
            appendLog(
                message: next.isCameraActive ? "\(device) active" : "\(device) stopped",
                kind: .camera,
                isActive: next.isCameraActive,
                timestamp: now
            )
            if next.isCameraActive {
                onCallActivated?(.camera, device)
            }
        }
    }

    public func toggleMuteDefaultInput() {
        let currentMuted = snapshot.isDefaultInputMuted ?? false
        if provider.setDefaultInputMuted(!currentMuted) {
            refresh()
        }
    }

    public var compactBadge: CompactStatusBadge? {
        switch (snapshot.isCameraActive, snapshot.isMicActive) {
        case (true, true):
            return CompactStatusBadge(text: "Cam•Mic", systemImage: "video.fill", tone: .emerald, isPulsing: true)
        case (true, false):
            return CompactStatusBadge(text: "Cam", systemImage: "video.fill", tone: .emerald, isPulsing: true)
        case (false, true):
            return CompactStatusBadge(text: "Mic", systemImage: "mic.fill", tone: .amber, isPulsing: true)
        case (false, false):
            return nil
        }
    }

    private func appendLog(message: String, kind: HardwareDeviceKind, isActive: Bool, timestamp: Date) {
        history.insert(
            HardwareActivityLogEntry(message: message, kind: kind, isActive: isActive, timestamp: timestamp),
            at: 0
        )
        if history.count > 12 {
            history.removeLast(history.count - 12)
        }
    }
}
