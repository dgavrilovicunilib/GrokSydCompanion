# GrokSyd Companion

GrokSyd is a small animated macOS desktop companion. V2 includes a Finder app icon, a universal Intel/Apple Silicon binary, three sprite sheets, draggable placement, and a five-minute movement pause after dragging.

## Install on another Mac

1. Download `GrokSydCompanion-v2-macOS-universal.zip` from the GitHub release.
2. Unzip it and move `GrokSydCompanion-v2.app` into `/Applications`.
3. On first launch, Control-click or right-click the app, choose **Open**, then confirm **Open**.

The current release is ad-hoc signed. macOS Gatekeeper may block an ordinary first double-click because it is not notarized by Apple. After the first approved launch, the app can be opened normally from Finder.

If macOS still preserves the download quarantine, run:

```bash
xattr -dr com.apple.quarantine /Applications/GrokSydCompanion-v2.app
```

For warning-free distribution to other users, sign with an Apple Developer ID certificate and submit the app to Apple's notarization service.

## Build a release ZIP

Install Xcode Command Line Tools, then run:

```bash
./build-release-v2.sh
```

The universal app ZIP is created at:

```text
dist/GrokSydCompanion-v2-macOS-universal.zip
```

Upload that ZIP as a GitHub Release asset. Using a release ZIP preserves the `.app` bundle structure and executable permissions.

## Launch locally

Double-click `GrokSydCompanion-v2.app` in Finder, or run:

```bash
open -g GrokSydCompanion-v2.app
```

The app runs as a menu-bar accessory, so it intentionally does not display a permanent Dock icon while running.
