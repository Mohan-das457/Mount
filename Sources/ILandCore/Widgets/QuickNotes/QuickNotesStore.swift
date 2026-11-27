import Foundation
import Observation

public struct QuickNote: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public let createdAt: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.isPinned = isPinned
    }
}

@MainActor
@Observable
public final class QuickNotesStore {
    public private(set) var notes: [QuickNote] = []
    private let storageURL: URL?

    public init(storageURL: URL? = nil) {
        self.storageURL = storageURL
        if let storageURL,
           let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([QuickNote].self, from: data) {
            self.notes = Self.sortedNotes(decoded)
        }
    }

    @discardableResult
    public func addNote(_ rawText: String, now: Date = Date()) -> QuickNote? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = QuickNote(text: trimmed, createdAt: now)
        notes.insert(note, at: 0)
        notes = Self.sortedNotes(notes)
        persist()
        return note
    }

    public func togglePin(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        notes = Self.sortedNotes(notes)
        persist()
    }

    public func deleteNote(id: UUID) {
        notes.removeAll { $0.id == id }
        persist()
    }

    public func clearAll() {
        notes.removeAll()
        persist()
    }

    public func exportAsMarkdown() -> String {
        guard !notes.isEmpty else { return "# Quick Notes\n\n_No notes yet._\n" }
        let formatter = ISO8601DateFormatter()
        let lines = notes.map { note in
            let prefix = note.isPinned ? "- [PIN]" : "-"
            return "\(prefix) \(note.text) _(\(formatter.string(from: note.createdAt)))_"
        }
        return "# iland Quick Notes\n\n" + lines.joined(separator: "\n") + "\n"
    }

    private static func sortedNotes(_ input: [QuickNote]) -> [QuickNote] {
        input.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private func persist() {
        guard let storageURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(notes) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
