import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
private final class QuickNotesDraftState {
    var draftText: String = ""
    var copiedID: UUID?
    var savedBanner: String?
}

@MainActor
public final class QuickNotesWidget: NotchWidgetDefinition {
    public let id: WidgetID = "quick-notes"
    public let metadata = WidgetMetadata(
        id: "quick-notes",
        title: "Quick Notes",
        shortTitle: "Notes",
        systemImage: "note.text",
        accentColorName: .amber,
        category: .quickActions,
        summary: "Capture a thought instantly without switching windows."
    )

    public let store: QuickNotesStore
    private let draftState = QuickNotesDraftState()

    public init(store: QuickNotesStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        guard !store.notes.isEmpty else { return nil }
        return CompactStatusBadge(
            text: "\(store.notes.count)",
            systemImage: "note.text",
            tone: .amber
        )
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        QuickNotesView(store: store, draftState: draftState, context: context)
    }
}

private struct QuickNotesView: View {
    let store: QuickNotesStore
    @Bindable var draftState: QuickNotesDraftState
    let context: WidgetContext

    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AccentTone.amber.color)

                    TextField("Jot a quick line and press Return…", text: $draftState.draftText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .focused($isInputFocused)
                        .onSubmit(submitNote)
                        .onTapGesture {
                            context.requestFocusKeyWindow()
                            isInputFocused = true
                        }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                Button(action: submitNote) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 26, height: 26)
                        .background(AccentTone.amber.color, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(draftState.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(action: saveMarkdownToDocuments) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Export notes to ~/Documents/iland-notes.md")
                .disabled(store.notes.isEmpty)
            }

            if let savedBanner = draftState.savedBanner {
                Text(savedBanner)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AccentTone.emerald.color)
            }

            if store.notes.isEmpty {
                VStack(spacing: 4) {
                    Spacer()
                    Text("No quick notes yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("Click the input box above and press Return to save.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.38))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(store.notes) { note in
                            noteRow(note)
                        }
                    }
                }
            }
        }
    }

    private func noteRow(_ note: QuickNote) -> some View {
        HStack(spacing: 8) {
            Button {
                store.togglePin(id: note.id)
            } label: {
                Image(systemName: note.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(note.isPinned ? AccentTone.amber.color : .white.opacity(0.35))
            }
            .buttonStyle(.plain)

            Text(note.text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(note.createdAt, style: .relative)
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.38))

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.text, forType: .string)
                draftState.copiedID = note.id
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if draftState.copiedID == note.id { draftState.copiedID = nil }
                }
            } label: {
                Image(systemName: draftState.copiedID == note.id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(draftState.copiedID == note.id ? AccentTone.emerald.color : .white.opacity(0.55))
            }
            .buttonStyle(.plain)

            Button {
                store.deleteNote(id: note.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func submitNote() {
        guard store.addNote(draftState.draftText) != nil else { return }
        draftState.draftText = ""
    }

    private func saveMarkdownToDocuments() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
        let target = docs.appendingPathComponent("iland-notes.md")
        try? store.exportAsMarkdown().write(to: target, atomically: true, encoding: .utf8)
        draftState.savedBanner = "Saved to ~/Documents/iland-notes.md"
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            draftState.savedBanner = nil
        }
    }
}
