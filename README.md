<div align="center">

<img src="packaging/icons/rayhum-256.png" alt="Rayhum Icon" width="112" height="112" />

# Rayhum

**A modern, native Liquid Glass video & music player powered by [`libmpv`](https://mpv.io/) and Qt 6.**

[![Latest Release](https://img.shields.io/github/v/release/rezabtuhin/rayhum?style=flat-square&color=22C55E&label=Release)](https://github.com/rezabtuhin/rayhum/releases/latest)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0--or--later-blue.svg?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Linux%20%7C%20Windows-informational?style=flat-square)](#download)
[![Engine](https://img.shields.io/badge/Engine-libmpv%20%2B%20Qt%206-7C3AED?style=flat-square)](https://mpv.io/)

[Download](#download) &nbsp;&bull;&nbsp;
[Screenshots](#screenshots) &nbsp;&bull;&nbsp;
[Features](#features) &nbsp;&bull;&nbsp;
[Shortcuts](#keyboard-shortcuts) &nbsp;&bull;&nbsp;
[Build from Source](#building-from-source) &nbsp;&bull;&nbsp;
[License](#license--credits)

<br />

<img src="docs/screenshots/home.png" alt="Rayhum Home Screen" width="920" />

</div>

---

## Download

Grab the latest prebuilt installer for your platform from [**GitHub Releases**](https://github.com/rezabtuhin/rayhum/releases/latest):

| Platform | Package | Notes |
| --- | --- | --- |
| **Fedora** (x86_64) | `.rpm` | Native RPM package (`sudo dnf install ./rayhum-*.rpm`) |
| **Ubuntu 25.04 / 26.04+** (x86_64) | `.deb` | Native DEB package (`sudo apt install ./rayhum_*.deb`) |
| **Any Linux Distro** (Ubuntu 24.04 LTS, Arch, etc.) | `.AppImage` | Portable all-in-one bundle with Qt 6.8 LTS (`chmod +x` and run) |
| **Windows 10 / 11** (x64) | `Setup-x64.exe` / `Portable.zip` | Includes `libmpv` & `ffmpeg` — zero extra setup |

> **Fedora tip:** For full hardware-accelerated H.264 / HEVC playback, make sure [RPM Fusion Free](https://rpmfusion.org/) is enabled (`mpv-libs` & `ffmpeg`).

---

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/video_player.png" alt="Video Theater" /><br />
      <sub><b>Video Theater</b> &mdash; Hardware-accelerated libmpv playback, live seek previews &amp; floating popovers</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/audio_player.png" alt="Audio Theater &amp; Synced Lyrics" /><br />
      <sub><b>Audio Theater</b> &mdash; Adaptive album-art backdrop, waveform seekbar &amp; karaoke lyrics</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/audio_library.png" alt="Music Library" /><br />
      <sub><b>Local Library</b> &mdash; Albums, Artists, Liked Songs &amp; Grid / List / Compact / Details views</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/settings.png" alt="Settings &amp; Themes" /><br />
      <sub><b>Liquid Glass Settings</b> &mdash; Dark, Light &amp; System themes with custom accent color picker</sub>
    </td>
  </tr>
</table>

---

## Features

### Design & Interface
- **Liquid Glass UI**: Frameless, translucent interface with native backdrop blur (KDE Plasma KWin & Windows 11 DWM Acrylic) and crisp fallbacks on other desktops.
- **Themes & Custom Accent**: Dark, Light, and System themes with a built-in manual Accent Color Picker and unified **Inter** typography.
- **Command Palette (`Ctrl+K`)**: Instant keyboard search across videos, songs, albums, artists, playlists, and player actions right from the title bar.
- **Built-In Liquid Glass File Browser**: Matching custom file and folder picker for opening media, subtitles, playlists, and library folders.

### Video Theater (`libmpv`)
- **Full `libmpv` Power**: Plays virtually any video/audio format (MKV, MP4, WebM, AV1, HEVC, FLAC, Opus, ALAC, network streams) with GPU hardware decoding (VA-API / NVDEC / D3D11VA) and styled `libass` subtitles.
- **Live Seekbar Frame Previews**: Hover anywhere on the timeline for smooth real-time video frame previews.
- **Exact Frame Screenshots**: Capture native-resolution video frames (with or without subtitles) into a preview modal to **copy to clipboard** or **save to disk**.
- **Complete Playback Controls**: Smooth playback speed slider, dual subtitle tracks & timing/scale adjustments, audio tracks, chapters, A–B loop, video filters (deinterlace, deband, rotate), screen-sleep inhibition, and automatic session & queue resume.

### Audio Theater & Synced Lyrics
- **Album-Art Adaptive Canvas**: Animated ambient backdrop and seekbar color extracted directly from each track's artwork, paired with an animated real-time waveform seekbar and audio format/bitrate badge.
- **Multi-Source Synced Lyrics**: Smooth syllable, word, and line-synced karaoke lyrics supporting local `.ttml` / `.lrc` files, embedded tags, and online sources with local caching and configurable source priority.
- **Persistent Mini Player & Queue**: Floating glass mini player with instant queue & playback restoration across app restarts, plus MPRIS2 media keys & taskbar integration on Linux.

### Local Library & Metadata Editor
- **Fast SQLite Media Library**: Watch your Video and Music folders with **Grid**, **List**, **Compact**, and **Details** views, YouTube-style watch progress indicators, live video montage & artist hero backdrops, automatic protected **Liked Songs** playlist, custom playlists, and M3U import.
- **Tabbed File Properties & Lossless Tag Editor**: Right-click any video or song for a 3-tab inspector (`General`, `Details`, `Edit`) combining file manager info, full `ffprobe` codec/HDR/stream/chapter diagnostics, atomic rename, owner permissions, and lossless metadata editing (`metaflac`, `mkvpropedit`, `ffmpeg -c copy`).

---

## Keyboard Shortcuts

<details>
<summary><b>Click to expand keyboard shortcuts</b></summary>

<br />

| Action | Shortcut |
| --- | --- |
| Play / Pause | `Space` or `K` |
| Seek backward / forward 5 s | `←` / `→` (`Shift`: ±1 s, `Ctrl`: ±30 s) |
| Seek backward / forward 10 s | `J` / `L` |
| Volume up / down (5%) | `↑` / `↓` or `0` / `9` |
| Mute / Unmute | `M` |
| Toggle Fullscreen | `F`, `F11`, or `Alt+Enter` |
| Playback speed -0.1× / +0.1× / Reset | `[` / `]` / `Backspace` |
| Step video frame backward / forward | `,` / `.` |
| Previous / Next item in queue | `P` / `N` (or `<` / `>`) |
| Previous / Next chapter | `PageDown` / `PageUp` |
| Toggle subtitles | `V` (`Z` / `X`: delay, `Shift+G` / `Shift+F`: size) |
| Native-resolution screenshot | `S` (`Shift+S`: without subtitles) |
| Toggle A–B loop | `A` |
| Deinterlace / Deband / Rotate 90° | `D` / `B` / `R` |
| Command Palette & Search | `Ctrl+K` or `Ctrl+P` |
| Open File / Open Network URL | `Ctrl+O` / `Ctrl+U` |
| Settings | `Ctrl+,` |
| Close modal / Exit fullscreen / Back | `Esc` |

</details>

---

## Building from Source

<details>
<summary><b>Fedora Linux</b></summary>

```bash
sudo dnf install gcc-c++ cmake ninja-build pkgconf-pkg-config \
    qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtquickcontrols2-devel \
    kf6-kwindowsystem-devel mpv-devel mesa-libGL-devel ffmpeg-free flac

cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release
cmake --build build -j
./build/rayhum
```

</details>

<details>
<summary><b>Ubuntu (25.04 / 26.04 LTS+)</b></summary>

```bash
sudo apt install build-essential cmake ninja-build pkg-config \
    qt6-base-dev qt6-declarative-dev qt6-declarative-dev-tools libqt6opengl6-dev \
    qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-dialogs \
    qml6-module-qtquick-effects qml6-module-qtquick-layouts qml6-module-qtquick-shapes \
    qml6-module-qtquick-templates qml6-module-qtquick-window libqt6sql6-sqlite \
    libmpv-dev libmpv2 ffmpeg flac

cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release
cmake --build build -j
./build/rayhum
```

*(Ubuntu 24.04 LTS ships Qt 6.4 without `QtQuick.Effects`; use the `.AppImage` release built with Qt 6.8 LTS.)*

</details>

<details>
<summary><b>Windows 10 / 11 (MSVC 2022 + Qt 6.8 LTS)</b></summary>

See [`.github/workflows/release.yml`](.github/workflows/release.yml) and [`packaging/windows/rayhum.iss`](packaging/windows/rayhum.iss) for the complete MSVC 2022 + `libmpv` + `windeployqt6` + Inno Setup build pipeline.

</details>

<details>
<summary><b>Command-Line Usage</b></summary>

```bash
rayhum /path/to/movie.mkv
rayhum /path/to/track1.flac /path/to/track2.flac
```

</details>

---

## Packaging & Architecture

| Component | Location |
| --- | --- |
| Fedora RPM Spec | [`packaging/fedora/rayhum.spec`](packaging/fedora/rayhum.spec) |
| Ubuntu / Debian Packaging | [`packaging/debian/`](packaging/debian) |
| Linux Desktop Entry & AppStream | [`packaging/linux/`](packaging/linux) |
| Windows Installer & Icon | [`packaging/windows/`](packaging/windows) |
| Multi-OS GitHub Actions CI | [`.github/workflows/release.yml`](.github/workflows/release.yml) |
| Self-Hosted Lyrics Worker | [`worker/`](worker) |

---

## License & Credits

Rayhum is free and open-source software licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**.

See [`LICENSE`](LICENSE) and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for complete copyright notices and acknowledgments, including [`libmpv`](https://mpv.io/), [Qt 6](https://www.qt.io/), [KDE Frameworks](https://api.kde.org/frameworks/), [FFmpeg](https://ffmpeg.org/), [`ytm-rs`](https://github.com/grapedjuice/ytm-rs), [Unison](https://unison.betterlyrics.org), [LRCLIB](https://lrclib.net), and [Inter](https://rsms.me/inter/).
