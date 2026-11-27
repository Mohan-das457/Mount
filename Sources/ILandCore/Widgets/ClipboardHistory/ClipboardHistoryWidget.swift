import Observation
import SwiftUI

@MainActor
@Observable
private final class ClipboardUIState {
    var copiedID: UUID?
}

@MainActor
public final class ClipboardHistoryWidget: NotchWidgetDefinition {
    public let id: WidgetID = "clipboard-history"
    public let metadata = WidgetMetadata(
        id: "clipboard-history",
        title: "Clipboard History",
        shortTitle: "Clipboard",
        systemImage: "doc.on.clipboard",
        accentColorName: .violet,
        category: .quickActions,
        summary: "Search and reuse your recently copied snippets."
    )

    public let store: ClipboardHistoryStore
    private let uiState = ClipboardUIState()

    public init(store: ClipboardHistoryStore) {
        self.store = store
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        ClipboardHistoryView(store: store, uiState: uiState, context: context)
    }
}

private struct ClipboardHistoryView: View {
    @Bindable var store: ClipboardHistoryStore
    @Bindable var uiState: ClipboardUIState
    let context: WidgetContext

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))

                    TextField("Filter clipboard history…", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .focused($isSearchFocused)
                        .onTapGesture {
                            context.requestFocusKeyWindow()
                            isSearchFocused = true
                        }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                Button("Clear") {
                    store.clearUnpinned()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .disabled(store.entries.allSatisfy { $0.isPinned })
            }

            if store.filteredEntries.isEmpty {
                VStack(spacing: 4) {
                    Spacer()
                    Text(store.entries.isEmpty ? "Clipboard history is empty" : "No matching snippets")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("Copy any text anywhere on your Mac to capture it here.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(store.filteredEntries) { entry in
                            entryRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func entryRow(_ entry: ClipboardEntry) -> some View {
        HStack(spacing: 8) {
            Button {
                store.togglePin(id: entry.id)
            } label: {
                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(entry.isPinned ? AccentTone.violet.color : .white.opacity(0.35))
            }
            .buttonStyle(.plain)

            Button {
                copy(entry)
            } label: {
                HStack(spacing: 8) {
                    Text(entry.singleLinePreview)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text("\(entry.text.count)c")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                copy(entry)
            } label: {
                Image(systemName: uiState.copiedID == entry.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(uiState.copiedID == entry.id ? AccentTone.emerald.color : .white.opacity(0.55))
            }
            .buttonStyle(.plain)

            Button {
                store.deleteEntry(id: entry.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.38))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func copy(_ entry: ClipboardEntry) {
        store.copyToPasteboard(id: entry.id)
        uiState.copiedID = entry.id
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if uiState.copiedID == entry.id { uiState.copiedID = nil }
        }
    }
}
