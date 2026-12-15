# Third-Party Notices & Attributions

Rayhum is licensed under the **GNU General Public License v3.0 or later (GPL-3.0-or-later)**. See [`LICENSE`](LICENSE) for the full license text.

Rayhum uses and integrates with the following open-source projects, libraries, fonts, and public APIs:

---

## Core Linked Libraries

### mpv / libmpv
- **Project:** https://github.com/mpv-player/mpv
- **License:** GNU GPL v2.0 or later (`GPL-2.0-or-later`) by default; LGPL v2.1 or later (`LGPL-2.1-or-later`) when built with `-Dgpl=false`.
- **Usage:** Rayhum dynamically links `libmpv` (`mpv/client.h`, `mpv/render_gl.h`) for hardware-accelerated video and audio playback, track/subtitle selection, and native-resolution GPU frame capture.

### Qt 6 (Open Source Edition)
- **Project:** https://www.qt.io / https://code.qt.io
- **License:** GNU LGPL v3.0 (`LGPL-3.0-only`) / GNU GPL v3.0 (`GPL-3.0-or-later`).
- **Usage:** UI framework (`Qt6Core`, `Qt6Gui`, `Qt6Qml`, `Qt6Quick`, `Qt6QuickControls2`, `Qt6QuickShapes`, `Qt6OpenGL`, `Qt6Sql`, `Qt6Concurrent`, `Qt6Network`, and optional `Qt6DBus` on Linux).

### KDE Frameworks — KWindowSystem *(Optional, Linux)*
- **Project:** https://invent.kde.org/frameworks/kwindowsystem
- **License:** GNU LGPL v2.1 or later (`LGPL-2.1-or-later`) / MIT.
- **Usage:** Optional native KDE Plasma / KWin glass backdrop blur behind translucent windows (`KWindowEffects`).

---

## Adapted Open-Source Code

### ytm-rs
- **Author:** `grapedjuice`
- **Project:** https://github.com/grapedjuice/ytm-rs
- **License:** GNU GPL v3.0 (`GPL-3.0-only`).
- **Usage:** The TTML/LRC/QRC lyrics parsing algorithms, instrumental gap detection, disk caching structure, and provider preference logic in `src/LyricsManager.h` and `src/LyricsManager.cpp` were adapted and ported to C++/Qt from `ytm-rs`.

---

## External Runtime CLI Tools

### FFmpeg / FFprobe
- **Project:** https://ffmpeg.org
- **License:** GNU LGPL v2.1+ / GNU GPL v2.0+ / GNU GPL v3.0 (depending on distribution build configuration).
- **Usage:** Invoked as separate subprocesses (`ffmpeg`, `ffprobe`) for media metadata inspection, audio waveform extraction, video thumbnails, hero montages, and lossless metadata remuxing (`-c copy`).
- **Binary Distribution Note:** On Linux, Rayhum uses the user's system-installed `ffmpeg` / `ffprobe`. In Windows packages bundling `ffmpeg.exe` / `ffprobe.exe`, the corresponding FFmpeg license and exact upstream source build link are shipped in the `LICENSES/` directory.

### FLAC (`metaflac`) *(Optional)*
- **Project:** https://xiph.org/flac/
- **License:** GNU GPL v2.0 or later (command-line tools) / BSD-3-Clause (libFLAC).
- **Usage:** Optional external tool invoked for instant in-place lossless FLAC tag editing when installed on the user's system.

### MKVToolNix (`mkvpropedit`) *(Optional)*
- **Project:** https://mkvtoolnix.download
- **License:** GNU GPL v2.0 or later.
- **Usage:** Optional external tool invoked for instant in-place Matroska title edits when installed on the user's system.

---

## Fonts

### Inter
- **Author:** Rasmus Andersson
- **Project:** https://rsms.me/inter/
- **License:** SIL Open Font License 1.1 (`OFL-1.1`).
- **Usage:** Primary UI typography family across Rayhum.

---

## Online Metadata & Lyrics Services

### Unison (Better Lyrics)
- **Service:** https://unison.betterlyrics.org
- **License:** Unison Community License (free for personal use and public, non-commercial open-source applications).
- **Usage:** Optional crowdsourced time-synced lyrics lookup.

### LRCLIB
- **Project / Service:** https://lrclib.net / https://github.com/tranxuanthang/lrclib
- **License:** MIT (open-source public lyrics database).
- **Usage:** Direct synced and plain lyrics lookup.

### TheAudioDB & Deezer Public Artist Metadata
- **Services:** https://www.theaudiodb.com / https://developers.deezer.com
- **Usage:** Optional artist portraits and backdrop artwork cached locally for the Music library and Home hero banner (strict exact artist-name matching, falling back to local embedded album artwork when offline or unavailable).

---

## Corresponding Source Offer (GPL v3.0 §6)

The complete corresponding source code for Rayhum is publicly available under the GNU GPL v3.0 or later. For binary distributions that bundle third-party GPL/LGPL libraries (such as Windows installers bundling `libmpv-2.dll`, `ffmpeg.exe`, `ffprobe.exe`, and Qt 6 DLLs), the exact upstream build versions and source links are included alongside each release.
