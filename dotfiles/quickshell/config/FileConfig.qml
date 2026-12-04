pragma Singleton
import Quickshell
import QtQuick
import qs.services

Singleton {
    id: root
    //
    readonly property string rootPath: "file:///etc/nixos/dotfiles"
    readonly property string configPath: "file:///home/ianh/.config"
    readonly property string scriptRootPath: rootPath + '/scripts'
    readonly property string assetsRootPath: rootPath + '/assets'
    readonly property string themesRootPath: rootPath + '/themes'
    readonly property string environmentRootPath: configPath
    readonly property string homePath: 'Music'

    function asset(key, fallback) {
        const path = Color.theme.assets?.[key] ?? fallback;
        return Qt.resolvedUrl(path.startsWith("/") ? path : `${assetsRootPath}/${path}`);
    }

    readonly property string splashArtPath: asset("splashArt", "frieren/camp-crop.jpg")
    readonly property string dashboardAppLauncher: asset("dashboardAppLauncher", "frieren/mimic.png")
    readonly property string youtubeConverter: asset("youtubeConverter", "global/youtube.png")
    readonly property string downloadingVideoMP3: asset("downloadingVideoMP3", "frieren/fern-pout.gif")
    readonly property string themeWizard: asset("themeWizard", "frieren/lookup.png")

    function getIconPath(iconName) {
        //for icons that are not from font packages
        return Qt.resolvedUrl(`${assetsRootPath}/icons/${iconName}`);
    }

    function getScriptPath(scriptName) {
        return Qt.resolvedUrl(`${scriptRootPath}/${scriptName}`);
    }

    function getEnvironmentPath(environmentName) {
        return Qt.resolvedUrl(`${environmentRootPath}/${environmentName}`);
    }

    // Icon paths object with pre-resolved URLs
    readonly property QtObject icons: QtObject {
        readonly property string nix: root.getIconPath("nixos.png")
        readonly property string gpu: root.getIconPath("gpu.svg")
        readonly property string cpu: root.getIconPath("cpu.svg")
        readonly property string ram: root.getIconPath("ram.svg")
        readonly property string media: root.getIconPath("media.svg")
        readonly property string workspace: root.getIconPath("lamp_on.png")
        readonly property string spark: root.getIconPath("spark.svg")
        readonly property string clock: root.getIconPath("clock.svg")
    }

    readonly property QtObject scripts: QtObject {
        readonly property string cava: root.getScriptPath('cava_startup.sh')
        readonly property string downloadYoutube: root.getScriptPath('yt_to_mp3/youtube_dl.sh')
        readonly property string saveMP3: root.getScriptPath('yt_to_mp3/create_mp3_metadata.sh')
        readonly property string extractMP3AlbumImage: root.getScriptPath('yt_to_mp3/extract_mp3_image.sh')
        readonly property string generateClaudeWallpaper: root.getScriptPath('ai_color_creator/generate_claude_wallpaper.sh')
        readonly property string artSearch: root.getScriptPath('ai_color_creator/art_search.sh')
        readonly property string cutArt: root.getScriptPath('ai_color_creator/cut_art.sh')
        readonly property string pixelIcons: root.getScriptPath('ai_color_creator/pixel_icons.sh')
        readonly property string thumb: root.getScriptPath('thumb.sh')
        readonly property string wallpaperCrop: root.getScriptPath('wallpaper_crop.sh')
        readonly property string gtkTheme: root.getScriptPath('gtk_theme.sh')
    }

    readonly property QtObject environment: QtObject {
        readonly property string wallhavenAPIKeyPath: root.getEnvironmentPath('wallhaven/api.json')
    }
}
