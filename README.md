# iland — Modular macOS Notch Widget App

A SwiftUI + AppKit macOS notch overlay app built as a Swift Package with a modular widget switcher, animated RGB notch lighting, and eleven built-in widgets.

---

## Install on Your Mac

### Option 1 — One-Line Install from GitHub (Recommended)
Builds natively on your Mac (Apple Silicon or Intel, no Gatekeeper quarantine warning) and installs to `/Applications/iland.app`:

```bash
curl -fsSL https://raw.githubusercontent.com/Mohan-das457/Mount/main/scripts/install.sh | bash
```

*(Requires macOS 14+ and Apple Command Line Tools — if missing, macOS prompts or run `xcode-select --install`.)*

### Option 2 — Clone & Install
```bash
git clone https://github.com/Mohan-das457/Mount.git
cd Mount
./scripts/install.sh
```

### Option 3 — Download Prebuilt `.dmg` (No Dev Tools Needed)
1. Download `iland-macOS.dmg` from [GitHub Releases](https://github.com/Mohan-das457/Mount/releases).
2. Open the DMG and drag `iland.app` into **Applications**.
3. **First open (ad-hoc signed build)**: Right-click (Control-click) `iland.app` in Applications → **Open** (or run `xattr -cr /Applications/iland.app`), then launch normally from Spotlight or Launchpad.

---

## Widgets Included

1. **Quick Notes** (`quick-notes`) — Capture quick lines in the notch, pin notes, copy, or export to `~/Documents/iland-notes.md`.
2. **Meeting Glance** (`meeting-glance`) — Live EventKit calendar integration with countdown badges, 1-minute start alerts, and one-click Zoom/Meet/Teams/Webex join buttons (plus a `Preview` mode when running unbundled).
3. **Clipboard History** (`clipboard-history`) — Background pasteboard history with search, pin, copy-back, and automatic deduplication.
4. **Mic & Camera Indicator** (`mic-camera`) — Live CoreAudio + CoreMediaIO hardware monitoring with ambient notch indicator badges, default input mute toggle, and event log.
5. **Focus Timer** (`focus-timer`) — Pomodoro/deep-work presets (`15m`, `25m`, `45m`, `5m Break`), progress ring, completion alerts + sound, and live ambient countdown badge.
6. **Music Controls** (`music-control`) — Control Apple Music or Spotify directly from the notch with live track info, equalizer bars, interactive seek bar, play/pause, skip, and volume control.
7. **Notifications & RGB Notch Light** (`notification-peek`) — Shows incoming notifications and active calls (from Mic/Camera hardware call detection, Focus Timer/Calendar alerts, and optional Accessibility Notification Center banner capture) while illuminating the notch perimeter with an animated **RGB rainbow edge light**.
8. **System Stats** (`system-stats`) — Live CPU load, memory usage, thermal status, and network download/upload speeds (with optional high-CPU notch ear badge).
9. **Battery & Charging** (`battery-status`) — Live percentage, charging animation, time remaining, Low Power Mode indicator, and low-battery RGB alerts.
10. **Mini Calculator & Converter** (`mini-calculator`) — Evaluate expressions, percentages (`18% of 2400`), and unit conversions (`5kg to lb`, `100c to f`, `2gb to mb`) right in the notch.
11. **Shortcut Launcher** (`shortcut-launcher`) — Quick grid to launch your favorite apps, folders, and scripts with a one-click file picker.

## Controls

- **Expand / Collapse**: Hover over the notch, click the notch, use the menu bar icon, or press `⌥Space` (`Option + Space`).
- **Switch Widgets**: Click a tab in the switcher rail, two-finger horizontal scroll over the top switcher bar, press `⌘[` / `⌘]` (`⌘←` / `⌘→`), or press `⌘1`–`⌘9`.
- **Pin / Settings**: Click the pin button to keep the notch open while typing, or the sliders button to toggle **RGB Light on Alerts & Calls**, **Hover to Expand**, **Launch at Login**, and widget order.
- **Permissions**:
  - **Calendar**: Prompted automatically in Meeting Glance when requesting calendar access.
  - **Music / Spotify**: Prompted on first Music Control command.
  - **Live macOS Notification Banners**: Optional — click **Enable Live Banners** inside the **Alerts** widget to open macOS Accessibility settings.

## Build & Package Manually

Run tests and verify build:

```bash
swift build
swift test
```

If running with CommandLineTools only (without Xcode installed), pass the TestingMacros plugin path for `swift test`:

```bash
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

Package a `.app` bundle or universal `.dmg`:

```bash
# Native build
./scripts/build-app.sh

# Universal (Apple Silicon + Intel) DMG installer
UNIVERSAL=1 ./scripts/build-dmg.sh
```

## Adding a New Widget

Every widget conforms to `NotchWidgetDefinition` and is registered once in `ILandCoordinator`:

```swift
@MainActor
final class WeatherWidget: NotchWidgetDefinition {
    let id: WidgetID = "weather"
    let metadata = WidgetMetadata(
        id: "weather",
        title: "Weather",
        shortTitle: "Weather",
        systemImage: "cloud.sun.fill",
        accentColorName: .blue,
        category: .awareness,
        summary: "Compact local temperature."
    )

    var compactBadge: CompactStatusBadge? { nil }

    func makeExpandedView(context: WidgetContext) -> some View {
        Text("24°C • Sunny")
    }
}
```

Then register it in `Sources/ILandCore/ILandBootstrapper.swift`:

```swift
registry.register(WeatherWidget())
```
