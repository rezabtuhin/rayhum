cmake_minimum_required(VERSION 3.21)

project(rayhum VERSION 1.0.2 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

include(GNUInstallDirs)

find_package(Qt6 REQUIRED COMPONENTS
    Core
    Gui
    Qml
    Quick
    QuickControls2
    OpenGL
    Sql
    Concurrent
    Network
)

find_package(OpenGL REQUIRED)
find_package(PkgConfig QUIET)
if(UNIX AND NOT APPLE)
    find_package(Qt6 QUIET COMPONENTS DBus)
    find_package(KF6WindowSystem QUIET)
endif()

# Locate libmpv:
#  1) Explicit -DMPV_ROOT=<path> (ideal on Windows with mpv-dev-x86_64)
#  2) Local build from a parent mpv repo (development convenience)
#  3) pkg-config (Fedora, Ubuntu, MSYS2)
#  4) Standard system library search
set(MPV_ROOT "" CACHE PATH "Optional root directory containing libmpv headers (include/mpv) and library (mpv.lib / libmpv.so)")
set(MPV_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")
set(_mpv_inc "")
set(_mpv_lib "")

if(MPV_ROOT)
    find_path(_mpv_root_inc mpv/client.h
        PATHS "${MPV_ROOT}/include" "${MPV_ROOT}"
        NO_DEFAULT_PATH
    )
    find_library(_mpv_root_lib
        NAMES mpv libmpv libmpv-2
        PATHS "${MPV_ROOT}/lib" "${MPV_ROOT}/lib64" "${MPV_ROOT}"
        NO_DEFAULT_PATH
    )
    if(_mpv_root_inc)
        set(_mpv_inc "${_mpv_root_inc}")
    endif()
    if(_mpv_root_lib)
        set(_mpv_lib "${_mpv_root_lib}")
    endif()
endif()

if(NOT _mpv_lib AND NOT WIN32)
    foreach(_candidate_build
        "${MPV_REPO_ROOT}/build"
        "${MPV_REPO_ROOT}/builddir"
    )
        if(EXISTS "${_candidate_build}/libmpv.so")
            set(_mpv_lib "${_candidate_build}/libmpv.so")
            set(_mpv_inc "${MPV_REPO_ROOT}/include")
            break()
        endif()
    endforeach()
endif()

if(NOT _mpv_lib AND PkgConfig_FOUND)
    pkg_check_modules(PKG_MPV QUIET mpv)
    if(PKG_MPV_FOUND)
        set(_mpv_lib "${PKG_MPV_LINK_LIBRARIES}")
        set(_mpv_inc "${PKG_MPV_INCLUDE_DIRS}")
    endif()
endif()

if(NOT _mpv_lib)
    find_library(_mpv_sys_lib NAMES mpv libmpv)
    if(_mpv_sys_lib)
        set(_mpv_lib "${_mpv_sys_lib}")
    elseif(UNIX AND NOT APPLE)
        find_file(_mpv_shared_lib
            NAMES libmpv.so.2 libmpv.so
            PATHS /usr/lib64 /lib64 /usr/lib /usr/lib/x86_64-linux-gnu /usr/local/lib
        )
        if(_mpv_shared_lib)
            set(_mpv_lib "${_mpv_shared_lib}")
        endif()
    endif()
endif()

if(NOT _mpv_inc)
    find_path(_mpv_sys_inc mpv/client.h
        PATHS "${MPV_REPO_ROOT}/include" /usr/include /usr/local/include
    )
    if(_mpv_sys_inc)
        set(_mpv_inc "${_mpv_sys_inc}")
    endif()
endif()

set(MPV_LIBRARY "${_mpv_lib}")
set(MPV_INCLUDE_DIR "${_mpv_inc}")

if(NOT MPV_LIBRARY OR NOT MPV_INCLUDE_DIR)
    message(FATAL_ERROR "Could not find libmpv headers/library. Install mpv-devel / libmpv-dev or pass -DMPV_ROOT=<path>.")
endif()

message(STATUS "Using libmpv library: ${MPV_LIBRARY}")
message(STATUS "Using mpv headers:    ${MPV_INCLUDE_DIR}")

qt_standard_project_setup(REQUIRES 6.5)
if(COMMAND qt_policy)
    qt_policy(SET QTP0004 NEW)
endif()

set(RAYHUM_EXTRA_SOURCES "")
if(WIN32)
    list(APPEND RAYHUM_EXTRA_SOURCES packaging/windows/rayhum.rc)
endif()

qt_add_executable(rayhum
    WIN32
    src/main.cpp
    src/MpvController.h
    src/MpvController.cpp
    src/MpvNativeDisplay.h
    src/MpvVideoItem.h
    src/MpvVideoItem.cpp
    src/HeroVideoPlayer.h
    src/HeroVideoPlayer.cpp
    src/SeekPreviewItem.h
    src/SeekPreviewItem.cpp
    src/AudioSignalPath.h
    src/AudioSignalPath.cpp
    src/SubtitleStyle.h
    src/SubtitleStyle.cpp
    src/AudioWaveformItem.h
    src/AudioWaveformItem.cpp
    src/LyricsManager.h
    src/LyricsManager.cpp
    src/MediaLibrary.h
    src/MediaLibrary.cpp
    src/MediaProperties.cpp
    src/MediaVisualsManager.h
    src/MediaVisualsManager.cpp
    src/ThumbnailProvider.h
    src/ThumbnailProvider.cpp
    src/AppSettings.h
    src/AppSettings.cpp
    src/FileBrowser.h
    src/FileBrowser.cpp
    src/ScreenInhibitor.h
    src/ScreenInhibitor.cpp
    src/ScreenshotManager.h
    src/ScreenshotManager.cpp
    src/ToolLocator.h
    src/WindowHelper.h
    ${RAYHUM_EXTRA_SOURCES}
)

set_source_files_properties(qml/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(rayhum
    URI Rayhum
    VERSION 1.0
    NO_CACHEGEN
    QML_FILES
        qml/Theme.qml
        qml/Main.qml
        qml/components/IconGlyph.qml
        qml/components/CustomTitleBar.qml
        qml/components/CommandPalette.qml
        qml/components/Sidebar.qml
        qml/components/MiniPlayer.qml
        qml/components/MediaCard.qml
        qml/components/HeroSlideshow.qml
        qml/components/AudioSignalPath.qml
        qml/components/AudioTheaterView.qml
        qml/components/LyricsPanel.qml
        qml/components/PlayerHud.qml
        qml/components/PlayerPopover.qml
        qml/components/OpenUrlDialog.qml
        qml/components/FileBrowserModal.qml
        qml/components/ColorPickerModal.qml
        qml/components/PropertiesModal.qml
        qml/components/ScreenshotModal.qml
        qml/components/SettingsModal.qml
        qml/components/SubtitleSettingsPanel.qml
        qml/components/SubtitlePreviewOverlay.qml
        qml/components/MediaContextMenu.qml
        qml/components/ViewModeSwitcher.qml
        qml/components/SegmentedTabs.qml
        qml/components/SmoothScrollView.qml
        qml/views/HomeView.qml
        qml/views/VideosView.qml
        qml/views/MusicView.qml
        qml/views/NetworkView.qml
        qml/views/QueueView.qml
        qml/views/PlaylistsView.qml
    RESOURCES
        assets/app-icon.png
        assets/app-icon-tight.png
)

target_include_directories(rayhum PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${MPV_INCLUDE_DIR}"
)

target_link_libraries(rayhum PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::OpenGL
    Qt6::Sql
    Qt6::Concurrent
    Qt6::Network
    OpenGL::GL
    ${MPV_LIBRARY}
)

if(UNIX AND NOT APPLE AND Qt6DBus_FOUND)
    target_sources(rayhum PRIVATE
        src/MprisController.h
        src/MprisController.cpp
    )
    target_link_libraries(rayhum PRIVATE Qt6::DBus)
    target_compile_definitions(rayhum PRIVATE MPV_HAS_MPRIS=1 MPV_HAS_DBUS_INHIBIT=1)
endif()

if(UNIX AND NOT APPLE AND KF6WindowSystem_FOUND)
    target_link_libraries(rayhum PRIVATE KF6::WindowSystem)
    target_compile_definitions(rayhum PRIVATE MPV_HAS_KWINDOWEFFECTS=1)
    message(STATUS "Enabling native KDE KWin glass backdrop blur via KF6::WindowSystem")
endif()

if(WIN32)
    target_link_libraries(rayhum PRIVATE dwmapi)
endif()

# Default self-hosted Cloudflare Worker lyrics proxy URL baked into builds
set(RAYHUM_LYRICS_PROXY_URL "https://rayhum-lyrics.telosneural.workers.dev/v2/lyrics" CACHE STRING "Default Rayhum lyrics proxy worker URL")

target_compile_definitions(rayhum PRIVATE
    RAYHUM_VERSION="${PROJECT_VERSION}"
    RAYHUM_DEFAULT_LYRICS_PROXY_URL="${RAYHUM_LYRICS_PROXY_URL}"
)

if(UNIX AND NOT APPLE)
    set_target_properties(rayhum PROPERTIES
        INSTALL_RPATH "$ORIGIN/../lib"
    )
endif()

# =============================================================================
# INSTALL RULES (Linux RPM / DEB / AppImage / Flatpak & Windows Staging)
# =============================================================================
install(TARGETS rayhum
    RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}"
)

if(UNIX AND NOT APPLE)
    install(FILES packaging/linux/rayhum.desktop
        DESTINATION "${CMAKE_INSTALL_DATADIR}/applications"
    )
    install(FILES packaging/linux/rayhum.metainfo.xml
        DESTINATION "${CMAKE_INSTALL_DATADIR}/metainfo"
    )
    foreach(_sz 64 128 256 512)
        install(FILES "packaging/icons/rayhum-${_sz}.png"
            DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/${_sz}x${_sz}/apps"
            RENAME "rayhum.png"
        )
    endforeach()
    install(FILES LICENSE THIRD_PARTY_NOTICES.md
        DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/rayhum"
    )
elseif(WIN32)
    install(FILES LICENSE THIRD_PARTY_NOTICES.md
        DESTINATION "LICENSES"
    )
endif()

# Optional deterministic unit tests (disabled by default so normal packaging has no Qt6Test dependency)
option(RAYHUM_BUILD_TESTS "Build deterministic unit tests" OFF)
if(RAYHUM_BUILD_TESTS)
    find_package(Qt6 QUIET COMPONENTS Test)
    if(Qt6Test_FOUND)
        enable_testing()
        add_executable(test_audio_signal_path
            tests/test_audio_signal_path.cpp
            src/AudioSignalPath.cpp
        )
        target_include_directories(test_audio_signal_path PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
        target_link_libraries(test_audio_signal_path PRIVATE Qt6::Core Qt6::Test)
        add_test(NAME test_audio_signal_path COMMAND test_audio_signal_path)

        add_executable(test_subtitle_style
            tests/test_subtitle_style.cpp
            src/SubtitleStyle.cpp
        )
        target_include_directories(test_subtitle_style PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
        target_link_libraries(test_subtitle_style PRIVATE Qt6::Core Qt6::Test)
        add_test(NAME test_subtitle_style COMMAND test_subtitle_style)
    else()
        message(WARNING "RAYHUM_BUILD_TESTS=ON but Qt6::Test was not found; skipping unit tests.")
    endif()
endif()
