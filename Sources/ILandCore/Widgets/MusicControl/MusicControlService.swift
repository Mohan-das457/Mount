import AppKit
import Foundation
import Observation

public enum MusicPlayerApp: String, CaseIterable, Codable, Sendable {
    case music = "Music"
    case spotify = "Spotify"

    public var bundleIdentifier: String {
        switch self {
        case .music: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
    }
}

public struct NowPlayingInfo: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String
    public let duration: Double
    public let elapsed: Double
    public let isPlaying: Bool
    public let sourceApp: String
    public let volume: Double?
    public let artworkData: Data?

    public init(
        title: String = "",
        artist: String = "",
        album: String = "",
        duration: Double = 0,
        elapsed: Double = 0,
        isPlaying: Bool = false,
        sourceApp: String = "",
        volume: Double? = nil,
        artworkData: Data? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.isPlaying = isPlaying
        self.sourceApp = sourceApp
        self.volume = volume
        self.artworkData = artworkData
    }

    public var isEmpty: Bool { title.isEmpty && artist.isEmpty }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, elapsed / duration))
    }

    public var formattedElapsed: String { formatTime(elapsed) }
    public var formattedDuration: String { formatTime(duration) }

    private func formatTime(_ t: Double) -> String {
        let total = Int(max(0, t))
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}

@MainActor
public protocol MusicControlProviding: AnyObject {
    func fetchNowPlaying(preferredApp: String) async -> NowPlayingInfo
    func playPause(app: String) async
    func nextTrack(app: String) async
    func previousTrack(app: String) async
    func seek(to seconds: Double, app: String) async
    func setVolume(_ volume: Double, app: String) async
}

/// Talks to running Apple Music or Spotify players via AppleScript.
/// Checks running applications first so closed players are never auto-launched during polling.
@MainActor
public final class MusicControlService: MusicControlProviding {
    public init() {}

    public func fetchNowPlaying(preferredApp: String = "Music") async -> NowPlayingInfo {
        let orderedApps: [MusicPlayerApp] = preferredApp == MusicPlayerApp.spotify.rawValue
            ? [.spotify, .music]
            : [.music, .spotify]

        for player in orderedApps where isRunning(player) {
            if let info = await fetchFromApp(player), !info.isEmpty {
                return info
            }
        }
        return NowPlayingInfo()
    }

    public func playPause(app: String = "Music") async {
        await runScript("tell application \"\(app)\" to playpause")
    }

    public func nextTrack(app: String = "Music") async {
        await runScript("tell application \"\(app)\" to next track")
    }

    public func previousTrack(app: String = "Music") async {
        await runScript("tell application \"\(app)\" to previous track")
    }

    public func seek(to seconds: Double, app: String = "Music") async {
        let target = max(0, Int(seconds.rounded()))
        await runScript("tell application \"\(app)\" to set player position to \(target)")
    }

    public func setVolume(_ volume: Double, app: String = "Music") async {
        let v = Int(max(0, min(100, (volume * 100).rounded())))
        await runScript("tell application \"\(app)\" to set sound volume to \(v)")
    }

    /// Parses delimited track fields returned by AppleScript into `NowPlayingInfo`.
    nonisolated public static func parseTrackPayload(_ raw: String, appName: String) -> NowPlayingInfo? {
        guard raw != "NOT_RUNNING", raw != "STOPPED", !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "|||")
        guard parts.count >= 6 else { return nil }

        let parseDouble: (String) -> Double = { text in
            let normalized = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
            return Double(normalized) ?? 0
        }

        var duration = parseDouble(parts[3])
        // Spotify's AppleScript `duration of current track` is in milliseconds.
        if appName == MusicPlayerApp.spotify.rawValue, duration >= 1000 {
            duration /= 1000.0
        }
        let elapsed = max(0, parseDouble(parts[4]))
        let isPlaying = parts[5].lowercased().contains("true")
        let volumeFraction: Double? = parts.count >= 7
            ? max(0, min(1, parseDouble(parts[6]) / 100.0))
            : nil

        return NowPlayingInfo(
            title: parts[0],
            artist: parts[1],
            album: parts[2],
            duration: max(0, duration),
            elapsed: elapsed,
            isPlaying: isPlaying,
            sourceApp: appName,
            volume: volumeFraction
        )
    }

    private func isRunning(_ player: MusicPlayerApp) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == player.bundleIdentifier && !$0.isTerminated
        }
    }

    private func fetchFromApp(_ player: MusicPlayerApp) async -> NowPlayingInfo? {
        let app = player.rawValue
        let script = """
        tell application "\(app)"
            if player state is not playing and player state is not paused then return "STOPPED"
            set t to name of current track
            set ar to artist of current track
            set al to album of current track
            set dur to duration of current track
            set pos to player position
            set pl to (player state is playing)
            set vol to sound volume
            return t & "|||" & ar & "|||" & al & "|||" & (dur as text) & "|||" & (pos as text) & "|||" & (pl as text) & "|||" & (vol as text)
        end tell
        """
        guard let raw = await runScript(script) else { return nil }
        guard var info = Self.parseTrackPayload(raw, appName: app) else { return nil }
        // Fetch artwork separately for Apple Music
        if player == .music {
            info = await attachArtwork(to: info, app: app)
        }
        return info
    }

    private func attachArtwork(to info: NowPlayingInfo, app: String) async -> NowPlayingInfo {
        let artScript = """
        tell application "\(app)"
            try
                set artData to data of artwork 1 of current track
                return artData
            on error
                return ""
            end try
        end tell
        """
        let artworkData = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let script = NSAppleScript(source: artScript)
                var errorDict: NSDictionary?
                let result = script?.executeAndReturnError(&errorDict)
                if let desc = result, desc.descriptorType != typeNull {
                    continuation.resume(returning: desc.data)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        guard let data = artworkData, !data.isEmpty else { return info }
        return NowPlayingInfo(
            title: info.title,
            artist: info.artist,
            album: info.album,
            duration: info.duration,
            elapsed: info.elapsed,
            isPlaying: info.isPlaying,
            sourceApp: info.sourceApp,
            volume: info.volume,
            artworkData: data
        )
    }

    @discardableResult
    private func runScript(_ source: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let script = NSAppleScript(source: source)
                var errorDict: NSDictionary?
                let result = script?.executeAndReturnError(&errorDict)
                continuation.resume(returning: result?.stringValue)
            }
        }
    }
}

@MainActor
@Observable
public final class MusicControlStore {
    public private(set) var nowPlaying: NowPlayingInfo = NowPlayingInfo()
    public var activeApp: String = MusicPlayerApp.music.rawValue
    public private(set) var volume: Double = 0.7
    public private(set) var isSeeking: Bool = false

    private let provider: MusicControlProviding
    private weak var notificationStore: NotificationStore?
    private var refreshTask: Task<Void, Never>?
    private var musicObserver: NSObjectProtocol?
    private var spotifyObserver: NSObjectProtocol?
    private var lastGlowedTrack: String = ""

    public init(provider: MusicControlProviding = MusicControlService(), notificationStore: NotificationStore? = nil) {
        self.provider = provider
        self.notificationStore = notificationStore
    }

    public func startMonitoring() {
        guard refreshTask == nil else { return }

        let center = DistributedNotificationCenter.default()
        musicObserver = center.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.activeApp = MusicPlayerApp.music.rawValue
                await self?.refresh()
            }
        }
        spotifyObserver = center.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.activeApp = MusicPlayerApp.spotify.rawValue
                await self?.refresh()
            }
        }

        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    public func stopMonitoring() {
        refreshTask?.cancel()
        refreshTask = nil
        let center = DistributedNotificationCenter.default()
        if let musicObserver { center.removeObserver(musicObserver) }
        if let spotifyObserver { center.removeObserver(spotifyObserver) }
        musicObserver = nil
        spotifyObserver = nil
    }

    public func refresh() async {
        let info = await provider.fetchNowPlaying(preferredApp: activeApp)
        let wasPlaying = nowPlaying.isPlaying
        let previousTrack = nowPlaying.title
        nowPlaying = info
        if !info.sourceApp.isEmpty {
            activeApp = info.sourceApp
        }
        if let vol = info.volume {
            volume = vol
        }
        // Trigger RGB glow when a new track starts playing
        let trackKey = "\(info.title)|\(info.sourceApp)"
        if info.isPlaying && !info.isEmpty && (trackKey != lastGlowedTrack || (!wasPlaying && info.isPlaying) || info.title != previousTrack) {
            lastGlowedTrack = trackKey
            notificationStore?.triggerGlow(for: .music)
        }
    }

    public func togglePlayPause() {
        let targetApp = activeApp
        if !nowPlaying.isEmpty {
            nowPlaying = NowPlayingInfo(
                title: nowPlaying.title,
                artist: nowPlaying.artist,
                album: nowPlaying.album,
                duration: nowPlaying.duration,
                elapsed: nowPlaying.elapsed,
                isPlaying: !nowPlaying.isPlaying,
                sourceApp: nowPlaying.sourceApp,
                volume: nowPlaying.volume,
                artworkData: nowPlaying.artworkData
            )
        }
        Task {
            await provider.playPause(app: targetApp)
            try? await Task.sleep(for: .milliseconds(250))
            await refresh()
        }
    }

    public func skipNext() {
        let targetApp = activeApp
        Task {
            await provider.nextTrack(app: targetApp)
            try? await Task.sleep(for: .milliseconds(350))
            await refresh()
        }
    }

    public func skipPrevious() {
        let targetApp = activeApp
        Task {
            await provider.previousTrack(app: targetApp)
            try? await Task.sleep(for: .milliseconds(350))
            await refresh()
        }
    }

    public func seek(to fraction: Double) {
        guard nowPlaying.duration > 0 else { return }
        let targetApp = activeApp
        let clamped = max(0, min(1, fraction))
        Task {
            isSeeking = true
            await provider.seek(to: clamped * nowPlaying.duration, app: targetApp)
            try? await Task.sleep(for: .milliseconds(250))
            await refresh()
            isSeeking = false
        }
    }

    public func setVolume(_ newVolume: Double) {
        let clamped = max(0, min(1, newVolume))
        volume = clamped
        let targetApp = activeApp
        Task {
            await provider.setVolume(clamped, app: targetApp)
        }
    }

    public var compactBadge: CompactStatusBadge? {
        guard !nowPlaying.isEmpty else { return nil }
        let shortTitle = String(nowPlaying.title.prefix(8))
        return CompactStatusBadge(
            text: nowPlaying.isPlaying ? shortTitle : "Paused",
            systemImage: nowPlaying.isPlaying ? "music.note" : "pause.fill",
            tone: .violet,
            isPulsing: nowPlaying.isPlaying
        )
    }
}
