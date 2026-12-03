import QtQuick
import Quickshell
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Expected args: [colorData, filePath, wallpaperPath]
    property var colorData: dependencyResult?.colorData ?? (args.length > 0 ? args[0] : null)
    property string filePath: args.length > 1 ? args[1] : "/etc/nixos/nix/themes"
    property string wallpaperPath: dependencyResult?.wallpaperPath || (args.length > 2 ? args[2] : "")

    jobName: "Save AI Colors"
    notificationIcon: "document-save"

    function execute() {
        const slug = wallpaperPath ? wallpaperPath.split("/").pop().replace(/\.[^.]*$/, "").toLowerCase().replace(/[^a-z0-9_-]+/g, "-") : colorData?.slug;
        if (!slug) {
            _setFailed(colorData ? "The slug was not found, so file name was not created" : "No color data provided");
            return;
        }
        const theme = Object.assign({}, colorData, { slug: slug }, wallpaperPath ? { wallpaper: wallpaperPath } : {});
        const splash = theme.splash;
        const sticker = theme.workspace?.file ?? "";
        const stickerOff = theme.workspace?.fileOff ?? "";
        const animation = theme.workspace?.animation;
        delete theme.splash;
        delete theme.workspace;
        const targetPath = `${filePath}/${slug}/theme.json`;
        const splashPath = `${filePath}/${slug}/assets/splash.jpg`;
        if (sticker)
            theme.workspaces = Object.assign({ offColor: "base04" }, theme.workspaces, { icon: `${filePath}/${slug}/assets/workspace.png` }, stickerOff ? { iconOff: `${filePath}/${slug}/assets/workspace-off.png` } : {}, animation ? { animation } : {});

        function write() {
            const writer = _createProcess(["sh", "-c", 'mkdir -p "$(dirname "$1")" && { [ -z "$3" ] || { mkdir -p "$(dirname "$1")/assets" && cp "$3" "$(dirname "$1")/assets/workspace.png" && { [ -z "$4" ] || cp "$4" "$(dirname "$1")/assets/workspace-off.png"; }; }; } && printf "%s\\n" "$2" > "$1" && { git -C "$(dirname "$1")" add --intent-to-add "$(dirname "$1")" 2>/dev/null || true; }', "sh", targetPath, JSON.stringify(theme, null, 2), sticker, stickerOff], null, data => console.error("Write error:", data), exitCode => {
                if (exitCode === 0) {
                    Quickshell.execDetached([FileConfig.scripts.gtkTheme.replace(/^file:\/\//, ""), targetPath, "build"]);
                    _setCompleted({ success: true, filePath: targetPath, folderName: slug, colorData: colorData, wallpaperPath: wallpaperPath });
                } else
                    _setFailed("Failed to write file (exit code: " + exitCode + ")");
            });
            writer.running = true;
        }

        if (!splash)
            return write();
        const cut = _createProcess([FileConfig.scripts.cutArt.replace(/^file:\/\//, ""), splash.full, splash.cx, splash.cy, splash.zoom, splashPath].map(String), null, null, exitCode => {
            if (exitCode === 0) {
                theme.assets = Object.assign({}, theme.assets, { splashArt: splashPath });
                theme.splashSource = splash.source;
            }
            write();
        });
        cut.running = true;
    }
}
