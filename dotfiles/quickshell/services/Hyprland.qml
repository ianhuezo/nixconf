pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.config

Singleton {
    id: root

    property bool updatingColors: false

    // Helper function to get hex string from QML color (returns format like "#rrggbb")
    function colorToHex(color) {
        return color.toString();
    }

    // Helper function to strip # from hex color
    function stripHash(hexColor) {
        return hexColor.replace("#", "");
    }

    // Update hyprland border colors using hyprctl
    function updateColors() {
        if (!Color.palette) {
            console.warn("Color palette not available for Hyprland");
            return;
        }

        if (updatingColors) {
            return;
        }

        updatingColors = true;

        // Build hyprctl commands for border colors
        let activeBorder1 = stripHash(colorToHex(Color.palette.base0C)) + "ee"; // Cyan with alpha
        let activeBorder2 = stripHash(colorToHex(Color.palette.base01)) + "ee"; // Dark bg with alpha
        let inactiveBorder = stripHash(colorToHex(Color.palette.base03)) + "aa"; // Darker with alpha

        hyprctlUpdater.command = ["sh", "-c",
            `hyprctl keyword general:col.active_border "rgba(${activeBorder1}) rgba(${activeBorder2}) 45deg" && ` +
            `hyprctl keyword general:col.inactive_border "rgba(${inactiveBorder})"`
        ];
        hyprctlUpdater.running = true;

        const screen = Quickshell.screens[0];
        const crop = Color.theme.wallpaperCrop;
        lockWallpaper.command = [FileConfig.scripts.wallpaperCrop.replace(/^file:\/\//, ""), Color.theme.wallpaper || Quickshell.env("HOME") + "/Pictures/frieren.png", screen ? (screen.width / screen.height).toFixed(4) : "1.7778"].concat(crop ? [`${crop.cx}`, `${crop.cy}`] : []);
        lockWallpaper.running = true;
    }

    Process {
        id: lockWallpaper
        stdout: StdioCollector {
            onStreamFinished: lockTheme.setText([`$wallpaper = ${text.trim()}`, `$text = rgba(${root.stripHash(root.colorToHex(Color.palette.base05))}cc)`, `$field = rgba(${root.stripHash(root.colorToHex(Color.palette.base00))}80)`, `$shadow = rgb(${root.stripHash(root.colorToHex(Color.palette.base00))})`].join("\n") + "\n")
        }
    }

    FileView {
        id: lockTheme
        path: Quickshell.env("HOME") + "/.config/hypr/hyprlock-theme.conf"
        preload: false
    }

    Process {
        id: hyprctlUpdater
        running: false

        onExited: (code, status) => {
            if (code !== 0) {
                console.error("Failed to update hyprland colors. Exit code:", code);
            }
            root.updatingColors = false;
        }
    }

    // Initialize colors on component load
    Component.onCompleted: {
        Qt.callLater(updateColors);
    }
}
