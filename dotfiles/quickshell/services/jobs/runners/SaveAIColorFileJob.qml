import QtQuick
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
        const slug = colorData?.slug;
        if (!slug) {
            _setFailed(colorData ? "The slug was not found, so file name was not created" : "No color data provided");
            return;
        }
        const theme = Object.assign({}, colorData, wallpaperPath ? { wallpaper: wallpaperPath } : {});
        const splash = theme.splash;
        delete theme.splash;
        const targetPath = `${filePath}/${slug}/theme.json`;
        const splashPath = `${filePath}/${slug}/assets/splash.jpg`;

        function write() {
            const writer = _createProcess(["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf "%s\\n" "$2" > "$1" && { git -C "$(dirname "$1")" add --intent-to-add "$(dirname "$1")" 2>/dev/null || true; }', "sh", targetPath, JSON.stringify(theme, null, 2)], null, data => console.error("Write error:", data), exitCode => {
                if (exitCode === 0)
                    _setCompleted({ success: true, filePath: targetPath, folderName: slug, colorData: colorData, wallpaperPath: wallpaperPath });
                else
                    _setFailed("Failed to write file (exit code: " + exitCode + ")");
            });
            writer.running = true;
        }

        if (!splash)
            return write();
        const cut = _createProcess([FileConfig.scripts.cutSplash.replace(/^file:\/\//, ""), splash.full, splash.cx, splash.cy, splash.zoom, splashPath].map(String), null, null, exitCode => {
            if (exitCode === 0) {
                theme.assets = Object.assign({}, theme.assets, { splashArt: splashPath });
                theme.splashSource = splash.source;
            }
            write();
        });
        cut.running = true;
    }
}
