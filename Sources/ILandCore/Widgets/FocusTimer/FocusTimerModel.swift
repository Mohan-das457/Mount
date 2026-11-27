import AppKit
import Foundation
import Observation

public enum FocusPreset: String, CaseIterable, Identifiable, Sendable {
    case sprint15
    case focus25
    case deep45
    case break5

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .sprint15: "15m"
        case .focus25: "25m"
        case .deep45: "45m"
        case .break5: "5m Break"
        }
    }

    public var durationSeconds: Int {
        switch self {
        case .sprint15: 15 * 60
        case .focus25: 25 * 60
        case .deep45: 45 * 60
        case .break5: 5 * 60
        }
    }

    public var isBreak: Bool {
        self == .break5
    }
}

@MainActor
@Observable
public final class FocusTimerStore {
    public private(set) var selectedPreset: FocusPreset = .focus25
    public private(set) var totalSeconds: Int
    public private(set) var remainingSeconds: Int
    public private(set) var isRunning: Bool = false
    public private(set) var completedSessionsToday: Int = 0
    public var sessionTitle: String = "Deep Focus"

    private var timerTask: Task<Void, Never>?
    private let onCompleteSound: () -> Void
    public var onTimerCompleted: ((_ title: String, _ isBreak: Bool) -> Void)?

    public init(
        initialPreset: FocusPreset = .focus25,
        onCompleteSound: @escaping () -> Void = {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
    ) {
        self.selectedPreset = initialPreset
        self.totalSeconds = initialPreset.durationSeconds
        self.remainingSeconds = initialPreset.durationSeconds
        self.onCompleteSound = onCompleteSound
    }

    public var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        let elapsed = totalSeconds - remainingSeconds
        return max(0, min(1, Double(elapsed) / Double(totalSeconds)))
    }

    public var formattedRemaining: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public var hasModifiedTime: Bool {
        isRunning || remainingSeconds < totalSeconds
    }

    public func selectPreset(_ preset: FocusPreset) {
        pause()
        selectedPreset = preset
        totalSeconds = preset.durationSeconds
        remainingSeconds = preset.durationSeconds
        if preset.isBreak && sessionTitle == "Deep Focus" {
            sessionTitle = "Short Break"
        } else if !preset.isBreak && sessionTitle == "Short Break" {
            sessionTitle = "Deep Focus"
        }
    }

    public func start() {
        guard !isRunning else { return }
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        isRunning = true
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    public func pause() {
        isRunning = false
        timerTask?.cancel()
        timerTask = nil
    }

    public func toggleStartPause() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    public func reset() {
        pause()
        remainingSeconds = totalSeconds
    }

    /// Advances the timer by 1 second (called by timer loop or unit tests).
    public func tick() {
        guard isRunning else { return }
        if remainingSeconds > 1 {
            remainingSeconds -= 1
        } else {
            remainingSeconds = 0
            pause()
            if !selectedPreset.isBreak {
                completedSessionsToday += 1
            }
            onCompleteSound()
            onTimerCompleted?(sessionTitle, selectedPreset.isBreak)
            AppEnvironment.postLocalNotificationIfSupported(
                title: selectedPreset.isBreak ? "Break Complete" : "Focus Session Complete",
                body: "\(sessionTitle) finished."
            )
        }
    }
}
