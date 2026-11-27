import AppKit
import Foundation
import Observation

public enum ShortcutKind: String, Codable, Sendable {
    case app
    case folder
    case script
    case url

    public var fallbackSymbol: String {
        switch self {
        case .app: "app.fill"
        case .folder: "folder.fill"
        case .script: "terminal.fill"
        case .url: "globe"
        }
    }
}

public struct ShortcutItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var target: String
    public var kind: ShortcutKind

    public init(
        id: UUID = UUID(),
        title: String,
        target: String,
        kind: ShortcutKind
    ) {
        self.id = id
        self.title = title
        self.target = target
        self.kind = kind
    }
}

@MainActor
@Observable
public final class ShortcutLauncherStore {
    public private(set) var items: [ShortcutItem] = []
    public var isEditing: Bool = false

    private let storageURL: URL?

    public init(storageURL: URL? = nil, seedDefaults: Bool = true) {
        self.storageURL = storageURL
        if let storageURL,
           let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([ShortcutItem].self, from: data) {
            self.items = decoded
        } else if seedDefaults {
            self.items = Self.defaultShortcuts()
            persist()
        }
    }

    public func addItem(url: URL) {
        let path = url.path
        let ext = url.pathExtension.lowercased()
        var isDir: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)

        let kind: ShortcutKind
        if ext == "app" {
            kind = .app
        } else if isDir.boolValue {
            kind = .folder
        } else if ["sh", "zsh", "bash", "command", "scpt", "py"].contains(ext) {
            kind = .script
        } else {
            kind = .folder
        }

        let cleanTitle = url.deletingPathExtension().lastPathComponent
        let item = ShortcutItem(title: cleanTitle.isEmpty ? url.lastPathComponent : cleanTitle, target: path, kind: kind)
        items.append(item)
        persist()
    }

    @discardableResult
    public func addCustom(title: String, target: String, kind: ShortcutKind) -> ShortcutItem? {
        let trimmedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTarget.isEmpty else { return nil }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? trimmedTarget : trimmedTitle
        let item = ShortcutItem(title: resolvedTitle, target: trimmedTarget, kind: kind)
        items.append(item)
        persist()
        return item
    }

    public func removeItem(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    public func openItem(id: UUID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        switch item.kind {
        case .app, .folder:
            NSWorkspace.shared.open(URL(fileURLWithPath: item.target))
        case .url:
            if let url = URL(string: item.target) {
                NSWorkspace.shared.open(url)
            }
        case .script:
            runScript(at: item.target)
        }
    }

    public func icon(for item: ShortcutItem) -> NSImage {
        switch item.kind {
        case .app, .folder, .script:
            if FileManager.default.fileExists(atPath: item.target) {
                return NSWorkspace.shared.icon(forFile: item.target)
            }
            return NSImage(systemSymbolName: item.kind.fallbackSymbol, accessibilityDescription: item.title) ?? NSImage()
        case .url:
            return NSImage(systemSymbolName: "globe", accessibilityDescription: item.title) ?? NSImage()
        }
    }

    private func runScript(at path: String) {
        let fileURL = URL(fileURLWithPath: path)
        if fileURL.pathExtension.lowercased() == "scpt" {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = [path]
            try? proc.run()
        } else if fileURL.pathExtension.lowercased() == "command" {
            NSWorkspace.shared.open(fileURL)
        } else {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = [path]
            try? proc.run()
        }
    }

    private func persist() {
        guard let storageURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(items) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    private static func defaultShortcuts() -> [ShortcutItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates: [(String, String, ShortcutKind)] = [
            ("Finder", "/System/Library/CoreServices/Finder.app", .app),
            ("Terminal", "/System/Applications/Utilities/Terminal.app", .app),
            ("Safari", "/Applications/Safari.app", .app),
            ("Notes", "/System/Applications/Notes.app", .app),
            ("Settings", "/System/Applications/System Settings.app", .app),
            ("Downloads", home.appendingPathComponent("Downloads").path, .folder),
            ("Desktop", home.appendingPathComponent("Desktop").path, .folder)
        ]

        return candidates.compactMap { title, path, kind in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return ShortcutItem(title: title, target: path, kind: kind)
        }
    }
}
