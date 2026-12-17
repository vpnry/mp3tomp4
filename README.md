# MP3toMP4

Offline macOS SwiftUI desktop app for Apple Silicon that converts MP3s (and M4A/WAV/AIFF/FLAC audio files) with cover art into MP4 videos using native AVFoundation and VideoToolbox hardware H.264.

## Features
- **Zero External Dependencies**: Pure native AVFoundation + CoreImage + VideoToolbox H.264 & AAC-LC 320 kbps (`shouldOptimizeForNetworkUse = true` faststart).
- **Single & Batch Queue**: Drop one or many audio files plus a default cover image; automatically reads ID3 title, artist, duration, and embedded album artwork, with per-track custom cover overrides.
- **Framing & Resolutions**:
  - **Blurred** ambient background + centered sharp artwork
  - **Fit Color** (auto-sampled dominant color, solid black, or custom color)
  - **Crop Fill**
  - Presets: **1080p HD** (`1920×1080`), **720p HD** (`1280×720`), **4K UHD** (`3840×2160`), and **Vertical 9:16** (`1080×1920`).
- **Optional Text Overlay**: Toggle Title & Artist overlay auto-filled from ID3 tags with editable text and bottom-left / bottom-center alignment.
- **Easy Output**: Saves `Song.mp4` next to `Song.mp3` (auto-numbering on collisions) or to a custom folder, with **Reveal in Finder** and a **Drag MP4** handle for dragging directly into a browser or Finder.

## Shortcuts
- `⌘O` — Add Audio Files
- `⇧⌘O` — Choose Default Cover Image
- `⌘E` — Export MP4
- `⌘.` — Cancel Export

## Build & Install
```zsh
swift test
./scripts/build_app.sh
```
This builds the release binary, generates `Resources/AppIcon.icns`, packages `build/MP3toMP4.app`, ad-hoc signs it, and installs it to `/Applications/MP3toMP4.app`.
