import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
private final class MusicControlViewState {
    var seekValue: Double = 0
    var isDragging: Bool = false
    var volumeValue: Double = 0.7
    var isDraggingVolume: Bool = false
    var vinylRotation: Double = 0
    var artworkImage: NSImage? = nil
    var lastArtworkData: Data? = nil
}

@MainActor
public final class MusicControlWidget: NotchWidgetDefinition {
    public let id: WidgetID = "music-control"
    public let metadata = WidgetMetadata(
        id: "music-control",
        title: "Music",
        shortTitle: "Music",
        systemImage: "music.note",
        accentColorName: .violet,
        category: .mediaAndControl,
        summary: "Control Apple Music or Spotify with track info, seek, and volume."
    )

    public let store: MusicControlStore
    private let viewState = MusicControlViewState()

    public init(store: MusicControlStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        store.compactBadge
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        MusicControlView(store: store, viewState: viewState)
    }
}

private struct MusicControlView: View {
    let store: MusicControlStore
    @Bindable var viewState: MusicControlViewState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if store.nowPlaying.isEmpty {
                emptyState
            } else {
                trackInfoRow
                seekBar
                transportControls
                bottomControlRow
            }
        }
        .onChange(of: store.nowPlaying.progress) { _, newVal in
            if !viewState.isDragging {
                viewState.seekValue = newVal
            }
        }
        .onChange(of: store.volume) { _, newVol in
            if !viewState.isDraggingVolume {
                viewState.volumeValue = newVol
            }
        }
        .onChange(of: store.nowPlaying.artworkData) { _, newData in
            if let data = newData, data != viewState.lastArtworkData {
                viewState.lastArtworkData = data
                viewState.artworkImage = NSImage(data: data)
            } else if newData == nil {
                viewState.artworkImage = nil
                viewState.lastArtworkData = nil
            }
        }
        .onAppear {
            viewState.seekValue = store.nowPlaying.progress
            viewState.volumeValue = store.volume
            if let data = store.nowPlaying.artworkData {
                viewState.artworkImage = NSImage(data: data)
                viewState.lastArtworkData = data
            }
            Task { await store.refresh() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "music.note.list")
                .font(.system(size: 24))
                .foregroundStyle(.white.opacity(0.35))
            Text("Nothing playing")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Start Music or Spotify, or tap Play below.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.42))

            HStack(spacing: 10) {
                Button {
                    store.togglePlayPause()
                } label: {
                    Label("Play \(store.activeApp)", systemImage: "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(AccentTone.violet.color, in: Capsule())
                }
                .buttonStyle(.plain)

                appPickerControl
            }
            .padding(.top, 4)

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var trackInfoRow: some View {
        HStack(spacing: 12) {
            artworkView

            VStack(alignment: .leading, spacing: 2) {
                Text(store.nowPlaying.title.isEmpty ? "Unknown Track" : store.nowPlaying.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !store.nowPlaying.artist.isEmpty {
                    Text(store.nowPlaying.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }

                if !store.nowPlaying.album.isEmpty {
                    Text(store.nowPlaying.album)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                }
            }

            Spacer()

            if store.nowPlaying.isPlaying {
                equalizerBars
            }
        }
    }

    private var artworkView: some View {
        ZStack {
            if let image = viewState.artworkImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .rotationEffect(.degrees(store.nowPlaying.isPlaying ? viewState.vinylRotation : 0))
                    .animation(
                        store.nowPlaying.isPlaying
                            ? .linear(duration: 8).repeatForever(autoreverses: false)
                            : .easeOut(duration: 0.4),
                        value: store.nowPlaying.isPlaying
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: AccentTone.violet.color.opacity(0.4), radius: store.nowPlaying.isPlaying ? 8 : 2)
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AccentTone.violet.color.opacity(0.55), AccentTone.blue.color.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    )
            }

            // Spinning ring overlay when playing
            if store.nowPlaying.isPlaying {
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [AccentTone.violet.color.opacity(0.8), .clear, AccentTone.blue.color.opacity(0.6), .clear],
                            center: .center
                        ),
                        lineWidth: 2
                    )
                    .frame(width: 52, height: 52)
                    .rotationEffect(.degrees(viewState.vinylRotation))
                    .animation(.linear(duration: 3).repeatForever(autoreverses: false), value: viewState.vinylRotation)
            }
        }
        .frame(width: 52, height: 52)
        .onAppear { startVinylRotation() }
        .onChange(of: store.nowPlaying.isPlaying) { _, isPlaying in
            if isPlaying { startVinylRotation() }
        }
    }

    private func startVinylRotation() {
        guard store.nowPlaying.isPlaying else { return }
        viewState.vinylRotation = 0
        withAnimation(.linear(duration: 8).repeatForever(autoreverses: false)) {
            viewState.vinylRotation = 360
        }
    }

    private var equalizerBars: some View {
        TimelineView(.animation(minimumInterval: 0.15)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<5, id: \.self) { i in
                    let phase = t * (1.8 + Double(i) * 0.4) + Double(i) * 1.1
                    let h = 4.0 + 11.0 * abs(sin(phase))
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(
                            LinearGradient(
                                colors: [AccentTone.violet.color, AccentTone.blue.color.opacity(0.7)],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(width: 3, height: h)
                        .animation(.easeInOut(duration: 0.15), value: h)
                }
            }
            .frame(width: 24, height: 18, alignment: .bottom)
        }
    }

    private var seekBar: some View {
        VStack(spacing: 2) {
            Slider(
                value: $viewState.seekValue,
                in: 0...1,
                onEditingChanged: { editing in
                    viewState.isDragging = editing
                    if !editing {
                        store.seek(to: viewState.seekValue)
                    }
                }
            )
            .tint(AccentTone.violet.color)
            .controlSize(.mini)

            HStack {
                Text(store.nowPlaying.formattedElapsed)
                Spacer()
                Text(store.nowPlaying.formattedDuration)
            }
            .font(.system(size: 9.5, design: .monospaced))
            .foregroundStyle(.white.opacity(0.45))
        }
    }

    private var transportControls: some View {
        HStack(spacing: 18) {
            Spacer()

            transportButton("backward.fill", size: 15) {
                store.skipPrevious()
            }

            Button {
                store.togglePlayPause()
            } label: {
                Image(systemName: store.nowPlaying.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(AccentTone.violet.color, in: Circle())
            }
            .buttonStyle(.plain)

            transportButton("forward.fill", size: 15) {
                store.skipNext()
            }

            Spacer()
        }
    }

    private func transportButton(_ systemImage: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.07), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private var bottomControlRow: some View {
        HStack(spacing: 10) {
            Image(systemName: viewState.volumeValue <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))

            Slider(
                value: $viewState.volumeValue,
                in: 0...1,
                onEditingChanged: { editing in
                    viewState.isDraggingVolume = editing
                    store.setVolume(viewState.volumeValue)
                }
            )
            .tint(.white.opacity(0.65))
            .controlSize(.mini)
            .frame(width: 110)

            Spacer()

            appPickerControl
        }
    }

    private var appPickerControl: some View {
        Picker("", selection: Binding(
            get: { store.activeApp },
            set: { newApp in
                store.activeApp = newApp
                Task { await store.refresh() }
            }
        )) {
            Text("Music").tag(MusicPlayerApp.music.rawValue)
            Text("Spotify").tag(MusicPlayerApp.spotify.rawValue)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 126)
        .colorScheme(.dark)
    }
}
