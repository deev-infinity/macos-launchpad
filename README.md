# Launchpad for macOS (Monterey Classic)

A native, full-screen macOS application launcher inspired by the classic **macOS Monterey Launchpad** — built from scratch in **Swift + SwiftUI** (with AppKit & Carbon) without Xcode GUI, developed and tested on a **MacBook Pro M1 (Apple Silicon)**.

## Features

- **Direct Application Scanning (No Spotlight Dependency)**
  Directly scans `/Applications`, `/System/Applications`, `/System/Applications/Utilities`, `~/Applications`, `/System/Cryptexes/App/System/Applications`, and `~/Desktop` (1–2 levels deep for `.app` bundles). Extracts localized display names (`CFBundleDisplayName` / `CFBundleName`) and high-resolution icons via `NSWorkspace.shared.icon(forFile:)` with safe fallbacks. Press **`⌘R`** (or click the refresh button) at any time to rescan.
- **macOS Monterey Visual Aesthetic**
  Borderless full-screen `NSWindow` (`.screenSaver` level across all Spaces) backed by `NSVisualEffectView` (`.hudWindow`, `.behindWindow`, dark appearance) for a rich, translucent blur over your desktop wallpaper.
- **7×5 Paged Grid & Smooth Navigation**
  Classic 7×5 icon layout with readable shadowed labels and clickable page indicator dots at the bottom. Flip pages with two-finger trackpad swipes, mouse wheel scrolling, or Left/Right arrow keys (`←` / `→`).
- **Folders & Full Drag-and-Drop**
  - Drag one app icon onto another to create a folder with a 3×3 mini-icon preview.
  - Drag apps into existing folders, reorder items within pages or across page edges, and drag apps out of an open folder back onto the grid.
  - Click a folder's title to rename it inline.
  - Pages, icon order, and folders are automatically persisted to `~/Library/Application Support/CustomLaunchpad/layout.json`.
- **Instant Search**
  Type anywhere as soon as Launchpad opens to filter all installed apps (including apps inside folders). Press **`Enter`** to launch the top match and immediately dismiss Launchpad.
- **Dock & Global Hotkey Activation**
  - Click the Launchpad icon in the **Dock** (`applicationShouldHandleReopen`), or toggle from anywhere with **`Option + Space`** or **`F4`** (registered via Carbon `RegisterEventHotKey`).
  - Stays resident in the background for instant reopening. Dismiss anytime with **`Esc`**, clicking the empty background, or launching an app.
- **Custom Native Rocket Icon**
  Includes a CoreGraphics script (`Scripts/generate_icon.swift`) that generates a high-resolution `.icns` icon combining the classic 3×3 colorful Launchpad grid with a stylized rocket.

---

## Installation (Pre-built Apple Silicon Release)

1. Download **`Launchpad-macOS-AppleSilicon.zip`** from the [Releases](https://github.com/deev-infinity/macos-launchpad/releases) page.
2. Unzip the archive and move **`Launchpad.app`** to `/Applications/`.
3. Remove the macOS quarantine attribute so the ad-hoc signed app launches cleanly:

   ```bash
   xattr -cr /Applications/Launchpad.app
   ```

4. Launch `/Applications/Launchpad.app` (and optionally keep it in your Dock).

---

## Building from Source

### Requirements

- macOS 13.0 or newer (developed & tested on MacBook Pro M1, Apple Silicon)
- Swift 5.10+ / Xcode Command Line Tools (`xcode-select --install`)

### Build & Install

```bash
git clone https://github.com/deev-infinity/macos-launchpad.git
cd macos-launchpad
chmod +x build.sh
./build.sh
```

`build.sh` automatically:
1. Compiles a native Apple Silicon (`arm64`) release binary via `arch -arm64 swift build -c release`.
2. Generates the multi-resolution `.iconset` and packages `AppIcon.icns` using `iconutil`.
3. Assembles `Launchpad.app` with `Info.plist`.
4. Copies it to `/Applications/Launchpad.app`, strips extended attributes (`xattr -cr`), and applies an ad-hoc signature (`codesign --force --deep --sign -`).

If you install manually, run:

```bash
xattr -cr /Applications/Launchpad.app
open /Applications/Launchpad.app
```

---

## Controls & Shortcuts

| Action | Shortcut / Gesture |
| --- | --- |
| Toggle Launchpad | `Option + Space`, `F4`, or Dock icon click |
| Launch first search result | `Enter` |
| Switch pages | Trackpad swipe, mouse wheel, `←` / `→`, or bottom dots |
| Refresh app list | `⌘R` or top-right refresh button |
| Close folder / dismiss Launchpad | `Esc` or click empty background |
| Quit background process | `⌘Q` (while Launchpad is focused) |

---

## Project Structure

```text
macos-launchpad/
├── Package.swift                      # Swift Package Manager manifest
├── build.sh                           # Native arm64 build, icon, bundle & install script
├── Scripts/
│   └── generate_icon.swift            # CoreGraphics classic Launchpad .iconset generator
└── Sources/Launchpad/
    ├── main.swift                     # NSApplication entry point
    ├── AppDelegate.swift              # Lifecycle, Dock reopen, menu bar & hotkey wiring
    ├── HotKeyManager.swift            # Carbon RegisterEventHotKey (Option+Space, F4)
    ├── Models.swift                   # App/folder models, layout DTOs & icon cache
    ├── AppScanner.swift               # Direct filesystem scanner & layout.json persistence
    ├── LaunchpadStore.swift           # State, search ranking, drag-and-drop & folder logic
    ├── LaunchpadWindow.swift          # Fullscreen NSVisualEffectView window & input monitors
    ├── LaunchpadView.swift            # Monterey 7x5 grid, folder modal & search UI
    └── SearchField.swift              # AppKit-backed search & inline folder title fields
```
