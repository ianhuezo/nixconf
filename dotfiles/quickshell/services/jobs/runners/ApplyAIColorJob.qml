import QtQuick
import qs.services
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Expected args: [themePath, wallpaperPath]
    property string themePath: dependencyResult?.filePath ?? (args.length > 0 ? args[0] : "")
    property string wallpaperPath: args.length > 1 ? args[1] : ""

    jobName: "Apply AI Colors"
    notificationIcon: "preferences-desktop-theme"

    function execute() {
        const slug = themePath.split("/").slice(-2)[0];
        if (!slug || !Color.applyTheme(slug, wallpaperPath)) {
            _setFailed("Failed to apply theme: " + themePath);
            return;
        }
        _setCompleted({ success: true, applied: true, themePath: themePath, wallpaperPath: wallpaperPath || Color.theme.wallpaper || "" });
    }
}
