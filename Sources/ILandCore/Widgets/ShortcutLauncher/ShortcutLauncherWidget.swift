import AppKit
import SwiftUI

@MainActor
public final class ShortcutLauncherWidget: NotchWidgetDefinition {
    public let id: WidgetID = "shortcut-launcher"
    public let metadata = WidgetMetadata(
        id: "shortcut-launcher",
        title: "Launcher",
        shortTitle: "Launch",
        systemImage: "square.grid.2x2.fill",
        accentColorName: .blue,
        category: .quickActions,
        summary: "Quick launch your favorite apps, folders, and scripts."
    )

    public let store: ShortcutLauncherStore

    public init(store: ShortcutLauncherStore) {
        self.store = store
    }

    public var compactBadge: CompactStatusBadge? {
        nil
    }

    public func makeExpandedView(context: WidgetContext) -> some View {
        ShortcutLauncherView(store: store, context: context)
    }
}

private struct ShortcutLauncherView: View {
    let store: ShortcutLauncherStore
    let context: WidgetContext

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Quick Launch")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))

                Spacer()

                Button {
                    pickFileOrApp()
                } label: {
                    Label("Add…", systemImage: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(AccentTone.blue.color)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(AccentTone.blue.color.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    store.isEditing.toggle()
                } label: {
                    Text(store.isEditing ? "Done" : "Edit")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(store.isEditing ? .black : .white.opacity(0.65))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(store.isEditing ? Color.white : Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if store.items.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text("No shortcuts yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("Tap Add… above to pin apps, folders, or scripts.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(store.items) { item in
                            shortcutTile(item)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func shortcutTile(_ item: ShortcutItem) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                if !store.isEditing {
                    store.openItem(id: item.id)
                    context.requestCollapse()
                }
            } label: {
                VStack(spacing: 4) {
                    Image(nsImage: store.icon(for: item))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 28, height: 28)

                    Text(item.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .padding(.horizontal, 4)
                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            if store.isEditing {
                Button {
                    store.removeItem(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AccentTone.coral.color)
                        .background(Color.black, in: Circle())
                }
                .buttonStyle(.plain)
                .offset(x: 3, y: -3)
            }
        }
    }

    private func pickFileOrApp() {
        context.setPinned(true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose apps, folders, or scripts to add to iland Launcher"

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            for url in panel.urls {
                store.addItem(url: url)
            }
        }
    }
}
