# Rayhum

A modern native desktop video and music player built with **Qt 6 / QML (C++20)** and **powered by [`libmpv`](https://mpv.io/)**.

## Highlights

- **Liquid Glass Interface**: Frameless macOS-inspired dark, light, and system themes with native backdrop blur (KDE Plasma KWin & Windows 11 DWM Acrylic), custom accent color picker, and unified `Inter` typography.
- **Hardware-Accelerated Video Theater**: GPU OpenGL `libmpv` playback with instant play/pause, live seekbar hover frame previews, native-resolution frame screenshots (save or copy to clipboard), dual subtitle tracks, chapters, playback speed slider, A-B loop, screen sleep inhibition, and session/track state resume.
- **Adaptive Audio Theater & Synced Lyrics**: Animated album-art-adaptive backdrop, real-time audio seekbar waveform, bitrate & format badge, play queue drawer, and syllable/word/line synced karaoke lyrics (Local `.ttml`/`.lrc`, embedded tags, Unison, LRCLIB, and self-hosted Cloudflare Worker aggregator).
- **Rich Local Library**: Fast SQLite indexing for Videos and Music with Grid, List, Compact, and Details view modes, Album & Artist detail pages, automatic protected **Liked Songs** playlist, custom playlists + M3U import, Command Palette (`Ctrl+K`), and custom Liquid Glass File Browser.
- **Full File Properties & Lossless Metadata Editor**: Tabbed file inspector (`General`, `Details`, `Edit`) showing file manager details (MIME, exact bytes, disk size, timestamps, permissions, volume) + deep `ffprobe` codec/HDR/stream/chapter breakdown + lossless tag editing (`metaflac` / `mkvpropedit` / `ffmpeg -c copy`), atomic file rename, and owner permission controls.

---

## Building from Source

### Fedora
```bash
sudo dnf install gcc-c++ cmake ninja-build pkgconf-pkg-config \
    qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtquickcontrols2-devel \
    kf6-kwindowsystem-devel mpv-devel mesa-libGL-devel ffmpeg-free flac

cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release
cmake --build build -j
./build/rayhum
```
*(For full H.264/HEVC hardware decoding on Fedora, enable RPM Fusion Free for `mpv-libs` and `ffmpeg`.)*

### Ubuntu (25.04 / 26.04 LTS)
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
*(Ubuntu 24.04 LTS ships Qt 6.4 without `QtQuick.Effects`; use the AppImage release built with Qt 6.8 LTS.)*

### Windows 10 / 11 (MSVC 2022 + Qt 6.8 LTS)
See [`.github/workflows/release.yml`](.github/workflows/release.yml) and [`packaging/windows/rayhum.iss`](packaging/windows/rayhum.iss) for the full MSVC + `windeployqt6` + Inno Setup build pipeline.

### Command-Line Usage
```bash
rayhum /path/to/movie.mkv
rayhum /path/to/track1.flac /path/to/track2.flac
```

---

## Packaging & CI

- **Fedora RPM:** [`packaging/fedora/rayhum.spec`](packaging/fedora/rayhum.spec)
- **Ubuntu DEB:** [`packaging/debian/`](packaging/debian)
- **Linux Desktop & AppStream:** [`packaging/linux/`](packaging/linux)
- **Windows Installer & Icon:** [`packaging/windows/`](packaging/windows)
- **GitHub Actions Multi-OS Release Pipeline:** [`.github/workflows/release.yml`](.github/workflows/release.yml)
- **Self-Hosted Lyrics Cloudflare Worker:** [`worker/`](worker)

---

## License & Credits

Rayhum is licensed under the **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)**.  
See [`LICENSE`](LICENSE) and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for complete copyright attributions (`libmpv`, `Qt 6`, `KDE Frameworks`, `FFmpeg`, `ytm-rs`, `Unison`, `LRCLIB`, and `Inter`).
