pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.config

Singleton {
    id: root

    property bool updatingWallpaper: false
    property string currentWallpaperPath: ""
    readonly property var transitions: ["left", "right", "top", "bottom", "wipe", "wave", "grow", "center", "any", "outer"]

    // Update wallpaper using swww
    function updateWallpaper(wallpaperPath, instant, crop) {
        if (!wallpaperPath || wallpaperPath.length === 0) {
            console.warn("No wallpaper path provided");
            return;
        }

        if (updatingWallpaper) {
            return;
        }

        updatingWallpaper = true;
        currentWallpaperPath = wallpaperPath;

        // Use swww img to set wallpaper
        swwwUpdater.command = ["sh", "-c", 'for o in $3; do swww img -o "${o%:*}" "$("$4" "$1" "${o#*:}" $5)" --transition-type "$2" --transition-fps 120 --transition-bezier 0,0,.58,1 --transition-duration 1.5; done', "sh", wallpaperPath, instant ? "none" : root.transitions[Math.floor(Math.random() * root.transitions.length)], Quickshell.screens.map(s => `${s.name}:${(s.width / s.height).toFixed(4)}`).join(" "), FileConfig.scripts.wallpaperCrop.replace(/^file:\/\//, ""), crop ? `${crop.cx} ${crop.cy}` : ""];
        swwwUpdater.running = true;
    }

    Process {
        id: swwwUpdater
        running: false

        onExited: (code, status) => {
            if (code !== 0) {
                console.error("Failed to update wallpaper. Exit code:", code);
            }
            root.updatingWallpaper = false;
        }
    }
}
