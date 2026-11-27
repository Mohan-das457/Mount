import AppKit
import Foundation
import Observation

public struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let copiedAt: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        copiedAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.text = text
        self.copiedAt = copiedAt
        self.isPinned = isPinned
    }

    public var singleLinePreview: String {
        text
            .replacingOccurrences(of: "\n", with: " ↵ ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
public protocol PasteboardClient: AnyObject {
    var changeCount: Int { get }
    func readString() -> String?
    func writeString(_ value: String)
}

@MainActor
public final class SystemPasteboardClient: PasteboardClient {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public var changeCount: Int {
        pasteboard.changeCount
    }

    public func readString() -> String? {
        pasteboard.string(forType: .string)
    }

    public func writeString(_ value: String) {
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }
}

@MainActor
@Observable
public final class ClipboardHistoryStore {
    public private(set) var entries: [ClipboardEntry] = []
    public var searchQuery: String = ""

    private let client: PasteboardClient
    private let maxEntries: Int
    private var lastObservedChangeCount: Int
    private var monitorTask: Task<Void, Never>?

    public init(client: PasteboardClient = SystemPasteboardClient(), maxEntries: Int = 30) {
        self.client = client
        self.maxEntries = max(1, maxEntries)
        self.lastObservedChangeCount = client.changeCount
        if let initial = client.readString() {
            record(text: initial)
        }
    }

    public func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.pollPasteboard()
                try? await Task.sleep(for: .milliseconds(600))
            }
        }
    }

    public func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    public var filteredEntries: [ClipboardEntry] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    public func pollPasteboard(now: Date = Date()) {
        let currentCount = client.changeCount
        guard currentCount != lastObservedChangeCount else { return }
        lastObservedChangeCount = currentCount
        if let text = client.readString() {
            record(text: text, at: now)
        }
    }

    public func record(text: String, at date: Date = Date()) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        var preservedPin = false
        if let existingIndex = entries.firstIndex(where: { $0.text == text }) {
            preservedPin = entries[existingIndex].isPinned
            entries.remove(at: existingIndex)
        }

        let entry = ClipboardEntry(text: text, copiedAt: date, isPinned: preservedPin)
        entries.insert(entry, at: 0)
        entries = Self.sortedEntries(entries)
        trimToCapacity()
    }

    public func copyToPasteboard(id: UUID, at date: Date = Date()) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        client.writeString(entry.text)
        lastObservedChangeCount = client.changeCount
        record(text: entry.text, at: date)
    }

    public func togglePin(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isPinned.toggle()
        entries = Self.sortedEntries(entries)
    }

    public func deleteEntry(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public func clearUnpinned() {
        entries.removeAll { !$0.isPinned }
    }

    private func trimToCapacity() {
        while entries.count > maxEntries {
            if let lastUnpinned = entries.lastIndex(where: { !$0.isPinned }) {
                entries.remove(at: lastUnpinned)
            } else {
                entries.removeLast()
            }
        }
    }

    private static func sortedEntries(_ input: [ClipboardEntry]) -> [ClipboardEntry] {
        input.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.copiedAt > rhs.copiedAt
        }
    }
}
