import AppKit
import ApplicationServices
import Foundation
import Observation

/// Watches real macOS Notification Center banners via the sanctioned Accessibility API (`AXObserver`)
/// when the user grants Accessibility trust, plus detects active call apps when Mic/Camera turns on.
@MainActor
@Observable
public final class SystemNotificationMonitor {
    public private(set) var isAccessibilityGranted: Bool = AXIsProcessTrusted()
    public private(set) var isMonitoring: Bool = false

    private let notificationStore: NotificationStore
    private var axObserver: AXObserver?
    private var observedPID: pid_t?
    private var pollTask: Task<Void, Never>?
    private var lastCapturedSignatures: [String: Date] = [:]

    public static let callAppBundleMap: [String: String] = [
        "com.apple.FaceTime": "FaceTime",
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "net.whatsapp.WhatsApp": "WhatsApp",
        "com.hnc.Discord": "Discord",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.cisco.webexmeetingsapp": "Webex",
        "com.google.Chrome": "Browser Call",
        "com.apple.Safari": "Safari Call"
    ]

    public init(notificationStore: NotificationStore) {
        self.notificationStore = notificationStore
    }

    public func refreshPermissionState() {
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityGranted {
            isAccessibilityGranted = trusted
        }
        if trusted && isMonitoring && axObserver == nil {
            attachNotificationCenterObserverIfPossible()
        }
    }

    public func requestAccessibilityPermission() {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissionState()
    }

    public func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        refreshPermissionState()
        if isAccessibilityGranted {
            attachNotificationCenterObserverIfPossible()
        }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                self.refreshPermissionState()
                if self.isAccessibilityGranted {
                    if self.axObserver == nil {
                        self.attachNotificationCenterObserverIfPossible()
                    }
                    self.scanNotificationCenterBanners()
                }
            }
        }
    }

    public func stop() {
        isMonitoring = false
        pollTask?.cancel()
        pollTask = nil
        detachObserver()
    }

    /// Infers the most likely active communication app when mic/camera activates.
    public func handleHardwareCallActivated(kind: HardwareDeviceKind, deviceName: String) {
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        let detectedApp: String
        if let frontBundle, let mapped = Self.callAppBundleMap[frontBundle] {
            detectedApp = mapped
        } else if let match = running.first(where: {
            guard let id = $0.bundleIdentifier else { return false }
            // Prefer dedicated call apps over generic browsers when in background
            return id != "com.google.Chrome" && id != "com.apple.Safari" && Self.callAppBundleMap[id] != nil
        }), let id = match.bundleIdentifier, let name = Self.callAppBundleMap[id] {
            detectedApp = name
        } else {
            detectedApp = kind == .camera ? "Video Call" : "Audio Call"
        }

        let subtitle = kind == .camera ? "Camera active (\(deviceName))" : "Microphone active (\(deviceName))"
        notificationStore.ingest(
            ILandNotification(
                appName: detectedApp,
                title: "\(detectedApp) Active",
                body: subtitle,
                kind: .call
            ),
            deduplicationWindowSeconds: 5
        )
    }

    private func attachNotificationCenterObserverIfPossible() {
        detachObserver()
        guard let ncApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.notificationcenterui"
        }) else {
            return
        }

        var observer: AXObserver?
        let status = AXObserverCreate(ncApp.processIdentifier, { _, element, _, refcon in
            guard let refcon else { return }
            let rawPtr = UnsafeMutableRawPointer(mutating: refcon)
            let box = Unmanaged<AXObserverBox>.fromOpaque(rawPtr).takeUnretainedValue()
            let strings = SystemNotificationMonitor.extractTexts(from: element)
            Task { @MainActor in
                box.monitor?.processBannerStrings(strings)
            }
        }, &observer)

        guard status == .success, let observer else { return }

        let box = AXObserverBox(monitor: self)
        self.observerBox = box
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        let appElement = AXUIElementCreateApplication(ncApp.processIdentifier)
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.axObserver = observer
        self.observedPID = ncApp.processIdentifier
    }

    private var observerBox: AXObserverBox?

    private func detachObserver() {
        if let observer = axObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        axObserver = nil
        observedPID = nil
        observerBox = nil
    }

    private func scanNotificationCenterBanners() {
        guard let ncApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.notificationcenterui"
        }) else {
            return
        }
        if let observedPID, observedPID != ncApp.processIdentifier {
            attachNotificationCenterObserverIfPossible()
        }

        let appElement = AXUIElementCreateApplication(ncApp.processIdentifier)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return
        }

        for window in windows {
            let texts = Self.extractTexts(from: window)
            if !texts.isEmpty {
                processBannerStrings(texts)
            }
        }
    }

    private static let ignoredChromeLabels: Set<String> = [
        "close", "options", "clear", "clear all", "reply",
        "mute", "show less", "notification center", "banner window"
    ]

    private func processBannerStrings(_ texts: [String]) {
        let cleaned = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { label in
                !label.isEmpty &&
                    label.count > 1 &&
                    !Self.ignoredChromeLabels.contains(label.lowercased())
            }
        guard !cleaned.isEmpty else { return }

        // Typical macOS banner AX texts: [AppName or Banner Group, Title, Body...] or [Title, Body]
        let appName: String
        let title: String
        let body: String
        if cleaned.count >= 3 {
            appName = cleaned[0]
            title = cleaned[1]
            body = cleaned.dropFirst(2).joined(separator: " ")
        } else if cleaned.count == 2 {
            appName = "Notification"
            title = cleaned[0]
            body = cleaned[1]
        } else {
            appName = "Notification"
            title = cleaned[0]
            body = ""
        }

        let signature = "\(appName)|\(title)|\(body)"
        let now = Date()
        lastCapturedSignatures = lastCapturedSignatures.filter { now.timeIntervalSince($0.value) < 12 }
        if lastCapturedSignatures[signature] != nil {
            return
        }
        lastCapturedSignatures[signature] = now

        let kind = RGBGlow.classify(appName: appName, title: title, body: body)
        notificationStore.ingest(
            ILandNotification(
                appName: appName,
                title: title,
                body: body,
                kind: kind,
                receivedAt: now
            ),
            deduplicationWindowSeconds: 12
        )
    }

    nonisolated private static func extractTexts(from element: AXUIElement, depth: Int = 0) -> [String] {
        guard depth < 10 else { return [] }
        var collected: [String] = []

        for attr in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
            var valRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr as CFString, &valRef) == .success,
               let text = valRef as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                collected.append(text)
                break
            }
        }

        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let children = childrenRef as? [AXUIElement] {
            for child in children.prefix(24) {
                collected.append(contentsOf: extractTexts(from: child, depth: depth + 1))
            }
        }
        return collected
    }
}

private final class AXObserverBox: @unchecked Sendable {
    weak var monitor: SystemNotificationMonitor?

    init(monitor: SystemNotificationMonitor) {
        self.monitor = monitor
    }
}
