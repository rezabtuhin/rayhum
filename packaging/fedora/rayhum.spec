Name:           rayhum
Version:        1.0.2
Release:        1%{?dist}
Summary:        Modern desktop video and music player powered by libmpv
License:        GPL-3.0-or-later
URL:            https://github.com/rezabtuhin/rayhum
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  cmake >= 3.21
BuildRequires:  gcc-c++
BuildRequires:  ninja-build
BuildRequires:  pkgconfig(mpv)
BuildRequires:  cmake(Qt6Core)
BuildRequires:  cmake(Qt6Gui)
BuildRequires:  cmake(Qt6Qml)
BuildRequires:  cmake(Qt6Quick)
BuildRequires:  cmake(Qt6QuickControls2)
BuildRequires:  cmake(Qt6OpenGL)
BuildRequires:  cmake(Qt6Sql)
BuildRequires:  cmake(Qt6Concurrent)
BuildRequires:  cmake(Qt6Network)
BuildRequires:  cmake(Qt6DBus)
BuildRequires:  cmake(KF6WindowSystem)
BuildRequires:  desktop-file-utils
BuildRequires:  appstream

Requires:       hicolor-icon-theme
Requires:       qt6-qtbase%{?_isa}
Requires:       qt6-qtbase-gui%{?_isa}
Requires:       qt6-qtdeclarative%{?_isa}
Recommends:     ffmpeg-free
Recommends:     flac
Recommends:     qt6-qtwayland%{?_isa}

%description
Rayhum is a native Qt 6 / QML desktop video and music player built on libmpv.
It features a Liquid Glass interface, hardware-accelerated playback, live
seekbar frame previews, native-resolution screenshots, adaptive Audio Theater
with synced karaoke lyrics, a full media library, and a tabbed file properties
and lossless metadata editor.

%prep
%autosetup -n %{name}-%{version}

%build
%cmake -GNinja -DCMAKE_BUILD_TYPE=Release
%cmake_build

%install
%cmake_install
desktop-file-validate %{buildroot}%{_datadir}/applications/rayhum.desktop
appstreamcli validate --no-net %{buildroot}%{_datadir}/metainfo/rayhum.metainfo.xml

%files
%license LICENSE THIRD_PARTY_NOTICES.md
%doc README.md
%{_bindir}/rayhum
%{_datadir}/applications/rayhum.desktop
%{_datadir}/metainfo/rayhum.metainfo.xml
%{_datadir}/icons/hicolor/*/apps/rayhum.png

%changelog
* Thu Dec 17 2026 Rayhum Contributors - 1.0.2-1
- Fix opening video/audio files from file manager exiting Theater Mode back to Home

* Tue Dec 15 2026 Rayhum Contributors - 1.0.1-1
- Eliminate video startup lag, add zero-FBO rounded corners, and cut RAM usage by ~75%

* Tue Dec 15 2026 Rayhum Contributors - 1.0.0-1
- Initial public release of Rayhum 1.0.0
