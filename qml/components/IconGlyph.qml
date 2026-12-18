import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property string name: ""
    property color color: Theme.ink
    property real strokeWidth: 1.75
    property bool filled: false
    property bool sharp: false
    property bool duotone: false
    property real secondaryOpacity: 0.42

    implicitWidth: 18
    implicitHeight: 18
    width: implicitWidth
    height: implicitHeight

    // Handcrafted 24x24 macOS-inspired Duotone icon dictionary:
    //   secFill: soft translucent base silhouette (0.42 opacity)
    //   priFill: crisp solid foreground accent (1.0 opacity)
    //   priStroke: crisp foreground vector stroke (1.0 opacity)
    //   priWidth: optional foreground stroke weight override
    readonly property var duotoneIcons: ({
        "home": {
            secFill: "M4.8 10.6 L12 4.6 L19.2 10.6 V18.8 A2.2 2.2 0 0 1 17.0 21 H14.4 V15.4 A1.4 1.4 0 0 0 13.0 14 H11.0 A1.4 1.4 0 0 0 9.6 15.4 V21 H7.0 A2.2 2.2 0 0 1 4.8 18.8 Z",
            priStroke: "M2.6 11.0 L12 3.2 L21.4 11.0",
            priWidth: 2.2
        },
        "videos": {
            secFill: "M2.8 6.8 A2.8 2.8 0 0 1 5.6 4 H18.4 A2.8 2.8 0 0 1 21.2 6.8 V17.2 A2.8 2.8 0 0 1 18.4 20 H5.6 A2.8 2.8 0 0 1 2.8 17.2 Z",
            priFill: "M9.8 8.6 C9.8 7.9 10.5 7.5 11.1 7.9 L16.4 11.3 C16.9 11.6 16.9 12.4 16.4 12.7 L11.1 16.1 C10.5 16.5 9.8 16.1 9.8 15.4 Z"
        },
        "music": {
            secFill: "M9.4 18.2 A3.2 2.4 0 1 1 3.0 18.2 A3.2 2.4 0 1 1 9.4 18.2 Z M20.6 16.2 A3.2 2.4 0 1 1 14.2 16.2 A3.2 2.4 0 1 1 20.6 16.2 Z",
            priFill: "M7.6 17.8 V6.2 C7.6 5.4 8.2 4.7 9.0 4.5 L18.8 2.6 C19.8 2.4 20.6 3.1 20.6 4.1 V15.8 H18.7 V7.6 L9.5 9.4 V17.8 Z"
        },
        "network": {
            secFill: "M12 3 A9 9 0 1 0 12 21 A9 9 0 1 0 12 3 Z",
            priStroke: "M12 3 A9 9 0 1 0 12 21 A9 9 0 1 0 12 3 Z M3.4 9.3 H20.6 M3.4 14.7 H20.6 M12 3 C14.6 5.5 15.8 8.6 15.8 12 C15.8 15.4 14.6 18.5 12 21 C9.4 18.5 8.2 15.4 8.2 12 C8.2 8.6 9.4 5.5 12 3 Z",
            priWidth: 1.5
        },
        "queue": {
            secFill: "M3.2 5.5 A1.2 1.2 0 0 1 4.4 4.3 H19.6 A1.2 1.2 0 0 1 19.6 6.7 H4.4 A1.2 1.2 0 0 1 3.2 5.5 Z M3.2 11.4 A1.2 1.2 0 0 1 4.4 10.2 H13.6 A1.2 1.2 0 0 1 13.6 12.6 H4.4 A1.2 1.2 0 0 1 3.2 11.4 Z M3.2 17.3 A1.2 1.2 0 0 1 4.4 16.1 H11.2 A1.2 1.2 0 0 1 11.2 18.5 H4.4 A1.2 1.2 0 0 1 3.2 17.3 Z",
            priFill: "M15.4 12.2 C15.4 11.6 16.1 11.2 16.6 11.5 L20.9 14.3 C21.4 14.6 21.4 15.4 20.9 15.7 L16.6 18.5 C16.1 18.8 15.4 18.4 15.4 17.8 Z"
        },
        "playlists": {
            secFill: "M3.4 6.6 A2.4 2.4 0 0 1 5.8 4.2 H14.8 A2.4 2.4 0 0 1 17.2 6.6 V17.4 A2.4 2.4 0 0 1 14.8 19.8 H5.8 A2.4 2.4 0 0 1 3.4 17.4 Z",
            priFill: "M6.4 8.2 A0.9 0.9 0 0 1 7.3 7.3 H13.4 A0.9 0.9 0 0 1 13.4 9.1 H7.3 A0.9 0.9 0 0 1 6.4 8.2 Z M6.4 12.0 A0.9 0.9 0 0 1 7.3 11.1 H11.6 A0.9 0.9 0 0 1 11.6 12.9 H7.3 A0.9 0.9 0 0 1 6.4 12.0 Z M19.9 8.2 L15.5 9.2 C15.0 9.3 14.7 9.7 14.7 10.2 V16.1 A2.4 2.0 0 1 0 16.6 18.0 V11.4 L20.2 10.5 C20.6 10.4 20.8 10.0 20.8 9.6 V8.9 C20.8 8.4 20.4 8.1 19.9 8.2 Z"
        },
        "settings": {
            secFill: "M10.4 3.2 C10.6 2.5 11.2 2.0 12.0 2.0 C12.8 2.0 13.4 2.5 13.6 3.2 L13.9 4.4 C14.6 4.6 15.2 4.9 15.8 5.2 L16.8 4.6 C17.5 4.2 18.3 4.3 18.9 4.9 C19.5 5.5 19.6 6.3 19.2 7.0 L18.6 8.0 C19.0 8.6 19.3 9.3 19.5 10.0 L20.7 10.3 C21.4 10.5 21.9 11.2 21.9 12.0 C21.9 12.8 21.4 13.5 20.7 13.7 L19.5 14.0 C19.3 14.7 19.0 15.4 18.6 16.0 L19.2 17.0 C19.6 17.7 19.5 18.5 18.9 19.1 C18.3 19.7 17.5 19.8 16.8 19.4 L15.8 18.8 C15.2 19.1 14.6 19.4 13.9 19.6 L13.6 20.8 C13.4 21.5 12.8 22.0 12.0 22.0 C11.2 22.0 10.6 21.5 10.4 20.8 L10.1 19.6 C9.4 19.4 8.8 19.1 8.2 18.8 L7.2 19.4 C6.5 19.8 5.7 19.7 5.1 19.1 C4.5 18.5 4.4 17.7 4.8 17.0 L5.4 16.0 C5.0 15.4 4.7 14.7 4.5 14.0 L3.3 13.7 C2.6 13.5 2.1 12.8 2.1 12.0 C2.1 11.2 2.6 10.5 3.3 10.3 L4.5 10.0 C4.7 9.3 5.0 8.6 5.4 8.0 L4.8 7.0 C4.4 6.3 4.5 5.5 5.1 4.9 C5.7 4.3 6.5 4.2 7.2 4.6 L8.2 5.2 C8.8 4.9 9.4 4.6 10.1 4.4 Z",
            priFill: "M12 8.8 A3.2 3.2 0 1 0 12 15.2 A3.2 3.2 0 1 0 12 8.8 Z"
        },
        "folder": {
            secFill: "M2.8 8.6 H21.2 V17.4 A2.6 2.6 0 0 1 18.6 20 H5.4 A2.6 2.6 0 0 1 2.8 17.4 Z",
            priFill: "M2.8 6.8 A2.4 2.4 0 0 1 5.2 4.4 H9.3 C10.0 4.4 10.6 4.7 11.0 5.2 L12.3 6.8 H18.6 A2.6 2.6 0 0 1 21.2 9.4 V9.6 H2.8 Z"
        },
        "folder-plus": {
            secFill: "M2.8 8.6 H21.2 V17.4 A2.6 2.6 0 0 1 18.6 20 H5.4 A2.6 2.6 0 0 1 2.8 17.4 Z",
            priFill: "M2.8 6.8 A2.4 2.4 0 0 1 5.2 4.4 H9.3 C10.0 4.4 10.6 4.7 11.0 5.2 L12.3 6.8 H18.6 A2.6 2.6 0 0 1 21.2 9.4 V9.6 H2.8 Z",
            priStroke: "M12 11.4 V16.8 M9.3 14.1 H14.7",
            priWidth: 1.9
        },
        "search": {
            secFill: "M11 4.2 A6.8 6.8 0 1 0 11 17.8 A6.8 6.8 0 1 0 11 4.2 Z",
            priStroke: "M11 4.2 A6.8 6.8 0 1 0 11 17.8 A6.8 6.8 0 1 0 11 4.2 Z M19.8 19.8 L15.8 15.8",
            priWidth: 1.9
        },
        "link": {
            secFill: "M9.5 14.5 A4.2 4.2 0 0 1 9.5 8.5 L12.2 5.8 A4.2 4.2 0 0 1 18.2 11.8 L15.5 14.5 A4.2 4.2 0 0 1 9.5 14.5 Z",
            priStroke: "M10 14 A4 4 0 0 0 15.7 14 L18.5 11.2 A4 4 0 0 0 12.8 5.5 L11.2 7 M14 10 A4 4 0 0 0 8.3 10 L5.5 12.8 A4 4 0 1 0 11.2 18.5 L12.8 17",
            priWidth: 1.9
        },
        "sidebar-open": {
            secFill: "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H9.5 V20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z",
            priStroke: "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H18 A2.5 2.5 0 0 1 20.5 6.5 V17.5 A2.5 2.5 0 0 1 18 20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z M9.5 4 V20",
            priWidth: 1.75
        },
        "sidebar-closed": {
            secFill: "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H18 A2.5 2.5 0 0 1 20.5 6.5 V17.5 A2.5 2.5 0 0 1 18 20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z",
            priStroke: "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H18 A2.5 2.5 0 0 1 20.5 6.5 V17.5 A2.5 2.5 0 0 1 18 20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z M8.5 8.2 V15.8",
            priWidth: 1.75
        },
        "monitor": {
            secFill: "M3.2 5.6 A2 2 0 0 1 5.2 3.6 H18.8 A2 2 0 0 1 20.8 5.6 V14.4 A2 2 0 0 1 18.8 16.4 H5.2 A2 2 0 0 1 3.2 14.4 Z",
            priStroke: "M8.8 20.2 H15.2 M12 16.4 V20.2",
            priWidth: 2.0
        },
        "moon": {
            secFill: "M20.4 14.2 A8 8 0 0 1 9.8 3.6 A8.2 8.2 0 1 0 20.4 14.2 Z",
            priStroke: "M20.4 14.2 A8 8 0 0 1 9.8 3.6 A8.2 8.2 0 1 0 20.4 14.2 Z",
            priWidth: 1.65
        },
        "sun": {
            secFill: "M12 7.5 A4.5 4.5 0 1 0 12 16.5 A4.5 4.5 0 1 0 12 7.5 Z",
            priStroke: "M12 2.5 V4.6 M12 19.4 V21.5 M4.9 4.9 L6.4 6.4 M17.6 17.6 L19.1 19.1 M2.5 12 H4.6 M19.4 12 H21.5 M4.9 19.1 L6.4 17.6 M17.6 6.4 L19.1 4.9",
            priWidth: 1.9
        },
        "lyrics": {
            secFill: "M8.8 6.2 A3.2 3.2 0 0 1 15.2 6.2 V11.5 A3.2 3.2 0 0 1 8.8 11.5 Z",
            priStroke: "M18.5 10.5 V11.5 A6.5 6.5 0 0 1 5.5 11.5 V10.5 M12 18 V21.5 M8.5 21.5 H15.5",
            priWidth: 1.85
        },
        "drive": {
            secFill: "M3.2 13.6 A2.4 2.4 0 0 1 5.6 11.2 H18.4 A2.4 2.4 0 0 1 20.8 13.6 V17.4 A2.4 2.4 0 0 1 18.4 19.8 H5.6 A2.4 2.4 0 0 1 3.2 17.4 Z",
            priStroke: "M4.0 12.2 L6.1 5.8 A2.0 2.0 0 0 1 8.0 4.4 H16.0 A2.0 2.0 0 0 1 17.9 5.8 L20.0 12.2 M7.2 15.5 H7.3 M10.6 15.5 H10.7",
            priWidth: 1.85
        },
        "download": {
            secFill: "M3.5 14.5 H20.5 V18.0 A2.2 2.2 0 0 1 18.3 20.2 H5.7 A2.2 2.2 0 0 1 3.5 18.0 Z",
            priStroke: "M12 3.5 V14.2 M8.2 10.6 L12 14.4 L15.8 10.6 M4.0 16.0 V18.0 A2.0 2.0 0 0 0 6.0 20.0 H18.0 A2.0 2.0 0 0 0 20.0 18.0 V16.0",
            priWidth: 1.9
        }
    })

    readonly property var strokePaths: ({
        "home": "M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5.5v-6.5h-5V21H4a1 1 0 0 1-1-1v-9.5z",
        "videos": "M3 6.5A1.5 1.5 0 0 1 4.5 5h15A1.5 1.5 0 0 1 21 6.5v11a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5v-11z M10 9.5l5 2.5-5 2.5v-5z",
        "music": "M9 18V6l11-2v12 M9 18a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z M20 16a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z",
        "network": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z M3.5 9h17 M3.5 15h17 M12 3c2.5 2.8 3.8 5.8 3.8 9s-1.3 6.2-3.8 9c-2.5-2.8-3.8-5.8-3.8-9s1.3-6.2 3.8-9z",
        "queue": "M4 6h16 M4 11h11 M4 16h8 M16 14l5 3-5 3v-6z",
        "playlists": "M4 6h12 M4 11h12 M4 16h8 M19 11v7 M19 18a2 2 0 1 1-4 0 2 2 0 0 1 4 0z",
        "settings": "M12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7z M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-1.8-.3 1.6 1.6 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.2a1.6 1.6 0 0 0-1-1.5 1.6 1.6 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.6 1.6 0 0 0 .3-1.8 1.6 1.6 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.2a1.6 1.6 0 0 0 1.5-1 1.6 1.6 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.6 1.6 0 0 0 1.8.3h.1a1.6 1.6 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.2a1.6 1.6 0 0 0 1 1.5 1.6 1.6 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0-.3 1.8v.1a1.6 1.6 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.2a1.6 1.6 0 0 0-1.4 1z",
        "search": "M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14z M20 20l-4.2-4.2",
        "menu": "M4 7h16 M4 12h16 M4 17h16",
        "sidebar-open": "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H18 A2.5 2.5 0 0 1 20.5 6.5 V17.5 A2.5 2.5 0 0 1 18 20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z M9.5 4 V20",
        "sidebar-closed": "M3.5 6.5 A2.5 2.5 0 0 1 6 4 H18 A2.5 2.5 0 0 1 20.5 6.5 V17.5 A2.5 2.5 0 0 1 18 20 H6 A2.5 2.5 0 0 1 3.5 17.5 Z M8.5 8.5 V15.5",
        "back": "M15 5l-7 7 7 7",
        "chevron-up": "M6 15l6-6 6 6",
        "chevron-down": "M6 9l6 6 6-6",
        "chevron-right": "M9 6l6 6-6 6",
        "folder": "M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5v-11z",
        "folder-plus": "M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5v-11z M12 10.5v5 M9.5 13h5",
        "plus": "M12 5v14 M5 12h14",
        "trash": "M4 7h16 M9 7V4h6v3 M7 7l1 13h8l1-13",
        "refresh": "M20 12a8 8 0 1 1-2.3-5.6L20 9 M20 4v5h-5",
        "shuffle": "M16 4h4v4 M4 18l16-14 M16 20h4v-4 M4 6l5 4.5 M14.5 15l5.5 5",
        "repeat": "M17 2.5 L20.5 6 L17 9.5 M3.5 10.5 V9 A3 3 0 0 1 6.5 6 H20.5 M7 21.5 L3.5 18 L7 14.5 M20.5 13.5 V15 A3 3 0 0 1 17.5 18 H3.5",
        "repeat-one": "M17 2.5 L20.5 6 L17 9.5 M3.5 10.5 V9 A3 3 0 0 1 6.5 6 H20.5 M7 21.5 L3.5 18 L7 14.5 M20.5 13.5 V15 A3 3 0 0 1 17.5 18 H3.5 M10.7 10.7 L12.3 9.3 V14.8 M10.9 14.8 H13.7",
        "volume": "M4 9.5h4l5-4v13l-5-4H4v-5z M16.5 8.5a5 5 0 0 1 0 7 M19 6a8.5 8.5 0 0 1 0 12",
        "volume-low": "M4 9.5h4l5-4v13l-5-4H4v-5z M16.5 9.5a3.5 3.5 0 0 1 0 5",
        "volume-mute": "M4 9.5h4l5-4v13l-5-4H4v-5z M16 9l5 6 M21 9l-5 6",
        "skip-back-10": "M9.57 15.41 L12.17 24.05 L20.81 21.44 M26.93 41.41 V23 L26.77 22.93 C26.77 22.93 24.19 26.62 22.6 27.71 M37.89 22.52 H37.90 A5.7 5.7 0 0 1 43.60 28.22 V35.71 A5.7 5.7 0 0 1 37.90 41.41 H37.89 A5.7 5.7 0 0 1 32.19 35.71 V28.22 A5.7 5.7 0 0 1 37.89 22.52 Z M12.14 23.94 a21.91 21.91 0 1 1 -0.91 13.25",
        "skip-fwd-10": "M23.93 41.41 V23 L23.77 22.93 C23.77 22.93 21.19 26.62 19.6 27.71 M34.89 22.52 H34.90 A5.7 5.7 0 0 1 40.60 28.22 V35.71 A5.7 5.7 0 0 1 34.90 41.41 H34.89 A5.7 5.7 0 0 1 29.19 35.71 V28.22 A5.7 5.7 0 0 1 34.89 22.52 Z M54.43 15.41 L51.83 24.05 L43.19 21.44 M51.86 23.94 a21.91 21.91 0 1 0 0.91 13.25",
        "prev": "M6 6v12 M18 6l-9 6 9 6V6z",
        "next": "M18 6v12 M6 6l9 6-9 6V6z",
        "subtitles": "M3 6.5A1.5 1.5 0 0 1 4.5 5h15A1.5 1.5 0 0 1 21 6.5v11a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5v-11z M7 13h4 M13 13h4 M7 16h7",
        "audio-track": "M4 12v-1a8 8 0 0 1 16 0v1 M4 14a2 2 0 0 1 2-2h1v6H6a2 2 0 0 1-2-2v-2z M17 12h1a2 2 0 0 1 2 2v2a2 2 0 0 1-2 2h-1v-6z",
        "chapters": "M4 6h2 M9 6h11 M4 12h2 M9 12h11 M4 18h2 M9 18h11",
        "speed": "M12 14l4-4 M4.9 17.5A9 9 0 1 1 19.1 17.5",
        "fullscreen": "M4 9V4h5 M15 4h5v5 M20 15v5h-5 M9 20H4v-5",
        "exit-fullscreen": "M9 4v5H4 M20 9h-5V4 M15 20v-5h5 M4 15h5v5",
        "minimize": "M3.5 19.5 H20.5",
        "maximize": "M4.5 4.5 H19.5 V19.5 H4.5 Z",
        "restore": "M8.5 4.0 H20.0 V15.5 H8.5 Z M4.5 9.0 V19.5 H15.0",
        "close": "M4.8 4.8 L19.2 19.2 M19.2 4.8 L4.8 19.2",
        "camera": "M4 8.5A1.5 1.5 0 0 1 5.5 7H8l1.5-2h5L16 7h2.5A1.5 1.5 0 0 1 20 8.5v9A1.5 1.5 0 0 1 18.5 19h-13A1.5 1.5 0 0 1 4 17.5v-9z M12 10a3 3 0 1 0 0 6 3 3 0 0 0 0-6z",
        "sliders": "M4 7h6 M14 7h6 M12 5a2 2 0 1 0 0 4 2 2 0 0 0 0-4z M4 17h10 M18 17h2 M16 15a2 2 0 1 0 0 4 2 2 0 0 0 0-4z",
        "check": "M5 12.5l4.5 4.5L19 7.5",
        "clock": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z M12 7v5l3.5 2",
        "heart": "M12 20.5 C12 20.5 3.6 15.2 3.6 9.2 A4.7 4.7 0 0 1 12 6.3 A4.7 4.7 0 0 1 20.4 9.2 C20.4 15.2 12 20.5 12 20.5 Z",
        "sort": "M4 7h12 M4 12h8 M4 17h4 M18 6v12 M15 15l3 3 3-3",
        "link": "M10 14a4 4 0 0 0 5.7 0l2.8-2.8a4 4 0 0 0-5.7-5.7L11.2 7 M14 10a4 4 0 0 0-5.7 0l-2.8 2.8a4 4 0 1 0 5.7 5.7L12.8 17",
        "rotate": "M20 11a8 8 0 1 1-2.3-5.6L20 7.5 M20 3.5v4h-4",
        "sun": "M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z M12 2.5v2 M12 19.5v2 M4.9 4.9l1.4 1.4 M17.7 17.7l1.4 1.4 M2.5 12h2 M19.5 12h2 M4.9 19.1l1.4-1.4 M17.7 6.3l1.4-1.4",
        "moon": "M20.4 14.2A8 8 0 0 1 9.8 3.6a8.2 8.2 0 1 0 10.6 10.6z",
        "monitor": "M3.5 5.5A1.5 1.5 0 0 1 5 4h14a1.5 1.5 0 0 1 1.5 1.5v9A1.5 1.5 0 0 1 19 16H5a1.5 1.5 0 0 1-1.5-1.5v-9z M9 20h6 M12 16v4",
        "lyrics": "M12 3a3.2 3.2 0 0 0-3.2 3.2v5.3a3.2 3.2 0 0 0 6.4 0V6.2A3.2 3.2 0 0 0 12 3z M18.5 10.5v1a6.5 6.5 0 0 1-13 0v-1 M12 18v3.5 M8.5 21.5h7",
        "copy": "M9 9h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2z M5 15H4a1.5 1.5 0 0 1-1.5-1.5v-9A1.5 1.5 0 0 1 4 3h9a1.5 1.5 0 0 1 1.5 1.5V6",
        "view-grid": "M4 4h6.5a1 1 0 0 1 1 1v6.5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1z M13.5 4H20a1 1 0 0 1 1 1v6.5a1 1 0 0 1-1 1h-6.5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1z M4 13.5h6.5a1 1 0 0 1 1 1V20a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-5.5a1 1 0 0 1 1-1z M13.5 13.5H20a1 1 0 0 1 1 1V20a1 1 0 0 1-1 1h-6.5a1 1 0 0 1-1-1v-5.5a1 1 0 0 1 1-1z",
        "view-list": "M4 5.5A1.5 1.5 0 0 1 5.5 4h3A1.5 1.5 0 0 1 10 5.5v3A1.5 1.5 0 0 1 8.5 10h-3A1.5 1.5 0 0 1 4 8.5v-3z M13 6h7 M13 9h5 M4 15.5A1.5 1.5 0 0 1 5.5 14h3a1.5 1.5 0 0 1 1.5 1.5v3A1.5 1.5 0 0 1 8.5 20h-3A1.5 1.5 0 0 1 4 18.5v-3z M13 16h7 M13 19h5",
        "view-compact": "M4 6h16 M4 10h16 M4 14h16 M4 18h16",
        "view-details": "M3.5 5.5A1.5 1.5 0 0 1 5 4h14a1.5 1.5 0 0 1 1.5 1.5v13A1.5 1.5 0 0 1 19 20H5a1.5 1.5 0 0 1-1.5-1.5v-13z M3.5 9h17 M9.5 9v11",
        "info": "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z M12 11v5.5 M12 7.6v.4",
        "drive": "M3.5 13.5A2 2 0 0 1 5.5 11.5h13a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-4z M4.2 12.2l2-6.2A1.8 1.8 0 0 1 7.9 4.8h8.2a1.8 1.8 0 0 1 1.7 1.2l2 6.2 M7.5 15.5h.1 M11 15.5h.1",
        "download": "M12 3.5v11 M8 10.5l4 4 4-4 M4 16v2.5A1.5 1.5 0 0 0 5.5 20h13a1.5 1.5 0 0 0 1.5-1.5V16",
        "file": "M6 3.5h7.5L18.5 8.5V19a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 19V5A1.5 1.5 0 0 1 6 3.5z M13.5 3.5v5h5",
        "file-audio": "M6 3.5h7.5L18.5 8.5V19a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 19V5A1.5 1.5 0 0 1 6 3.5z M13.5 3.5v5h5 M10.5 16.5a1.5 1.5 0 1 1-3 0 1.5 1.5 0 0 1 3 0z M10.5 16.5v-4.5l4-1v4.5 M14.5 15.5a1.5 1.5 0 1 1-3 0 1.5 1.5 0 0 1 3 0z",
        "waveform": "M3 12h3l2.2-6 3.2 12 2.4-8.5L15.8 14l1.7-2H21",
        "cpu": "M7.5 7.5h9v9h-9z M10 10h4v4h-4z M9.5 4v3.5 M14.5 4v3.5 M9.5 16.5V20 M14.5 16.5V20 M4 9.5h3.5 M4 14.5h3.5 M16.5 9.5H20 M16.5 14.5H20",
        "audio-plug": "M12 3v3.5 M10 6.5h4v5a2 2 0 0 1-4 0v-5z M12 13.5V21 M9 10h6",
        "eye": "M2.5 12S6 6 12 6s9.5 6 9.5 6-3.5 6-9.5 6-9.5-6-9.5-6z M12 9.2a2.8 2.8 0 1 0 0 5.6 2.8 2.8 0 0 0 0-5.6z",
        "eye-off": "M3.5 3.5l17 17 M10.6 6.2A9.8 9.8 0 0 1 12 6c6 0 9.5 6 9.5 6a16.5 16.5 0 0 1-3.1 3.9 M6.6 7.5A15.8 15.8 0 0 0 2.5 12s3.5 6 9.5 6a9.5 9.5 0 0 0 3.7-.7",
        "arrow-up": "M12 19V5 M6.5 10.5L12 5l5.5 5.5"
    })

    readonly property var fillPaths: ({
        "play": "M6.5 4.8v14.4c0 .9 1 1.4 1.8.9l11.2-7.2a1.05 1.05 0 0 0 0-1.8L8.3 3.9c-.8-.5-1.8 0-1.8.9z",
        "pause": "M6 5h4v14H6z M14 5h4v14h-4z",
        "heart-filled": "M12 21.0 C11.6 21.0 11.2 20.85 10.9 20.6 C8.3 18.6 3.0 14.3 3.0 9.1 C3.0 5.9 5.5 3.5 8.5 3.5 C10.1 3.5 11.3 4.2 12.0 5.2 C12.7 4.2 13.9 3.5 15.5 3.5 C18.5 3.5 21.0 5.9 21.0 9.1 C21.0 14.3 15.7 18.6 13.1 20.6 C12.8 20.85 12.4 21.0 12 21.0 Z",
        "music-note": "M11.0 3.4 V14.05 A3.8 3.8 0 1 0 13.2 17.5 V8.2 C15.4 8.7 17.2 10.1 17.5 12.3 C17.6 13.0 18.5 13.0 18.7 12.3 C19.4 9.5 18.1 6.7 15.2 5.3 C14.1 4.8 13.5 4.0 13.2 3.4 C12.9 2.7 11.0 2.7 11.0 3.4 Z"
    })

    readonly property var duoSpec: (duotone && duotoneIcons[name] !== undefined) ? duotoneIcons[name] : null
    readonly property bool isDuotone: duoSpec !== null
    readonly property bool isFillIcon: !isDuotone && (filled || (fillPaths[name] !== undefined))
    readonly property string svgData: isFillIcon ? (fillPaths[name] || strokePaths[name] || "") : (strokePaths[name] || "")
    readonly property real viewBoxSize: (name === "skip-back-10" || name === "skip-fwd-10") ? 64.0 : 24.0
    readonly property color secondaryColor: Qt.rgba(root.color.r, root.color.g, root.color.b, root.secondaryOpacity)

    // Standard single-layer icon (strokes & solid fills)
    Shape {
        visible: !root.isDuotone
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: false

        transform: Scale {
            xScale: root.width / root.viewBoxSize
            yScale: root.height / root.viewBoxSize
        }

        ShapePath {
            strokeColor: root.isFillIcon ? "transparent" : root.color
            strokeWidth: root.isFillIcon ? 0 : (root.strokeWidth * root.viewBoxSize / 24.0)
            fillColor: root.isFillIcon ? root.color : "transparent"
            capStyle: root.sharp ? ShapePath.FlatCap : ShapePath.RoundCap
            joinStyle: root.sharp ? ShapePath.MiterJoin : ShapePath.RoundJoin

            PathSvg {
                path: root.svgData
            }
        }
    }

    // Two-layer monochrome Duotone icon (translucent base silhouette + crisp solid/stroked foreground)
    Shape {
        visible: root.isDuotone
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: false

        transform: Scale {
            xScale: root.width / 24.0
            yScale: root.height / 24.0
        }

        // Layer 1: Translucent duotone secondary fill
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillColor: (root.duoSpec && root.duoSpec.secFill) ? root.secondaryColor : "transparent"

            PathSvg {
                path: (root.duoSpec && root.duoSpec.secFill) ? root.duoSpec.secFill : ""
            }
        }

        // Layer 2a: Primary solid foreground fill
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillColor: (root.duoSpec && root.duoSpec.priFill) ? root.color : "transparent"

            PathSvg {
                path: (root.duoSpec && root.duoSpec.priFill) ? root.duoSpec.priFill : ""
            }
        }

        // Layer 2b: Primary foreground stroke accent
        ShapePath {
            strokeColor: (root.duoSpec && root.duoSpec.priStroke) ? root.color : "transparent"
            strokeWidth: (root.duoSpec && root.duoSpec.priWidth) ? root.duoSpec.priWidth : 1.85
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: (root.duoSpec && root.duoSpec.priStroke) ? root.duoSpec.priStroke : ""
            }
        }
    }
}
