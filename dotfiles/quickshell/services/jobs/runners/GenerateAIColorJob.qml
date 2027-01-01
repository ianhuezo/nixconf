import QtQuick
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    readonly property string wallpaperPath: args[0] ?? ""
    readonly property string backend: args[1] ?? "claude"
    property string output: ""

    jobName: "Generate AI Colors"
    notificationIcon: "preferences-desktop-theme"
    enableProgressNotifications: true

    function execute() {
        if (!wallpaperPath)
            return _setFailed("No wallpaper path provided");

        _updateProgress(20, "Starting AI color generation...");
        const script = FileConfig.scripts.generateWallpaper.replace(/^file:\/\//, "");
        const process = _createProcess([script, backend, wallpaperPath], data => output += data,
            data => console.log(backend, data.trim()), code => finish(code));
        if (!process)
            return _setFailed("Failed to create AI generation process");
        process.running = true;
    }

    function finish(code) {
        if (backend === "omp" && code === 69)
            return _setFailed("Start Hy4.1 Flash on the Spark pair first");
        if (code !== 0)
            return _setFailed(`${backend} theme generation failed (exit ${code})`);
        let data;
        try {
            data = JSON.parse(output);
        } catch (e) {
            return _setFailed("Invalid theme JSON: " + e);
        }
        if (!Array.isArray(data?.variants) || !data.variants.length || !data.variants.every(v => v?.palette?.base00 && v.palette.base05))
            return _setFailed("No usable palettes in theme response");
        const crop = data.crop?.cx >= 0 && data.crop.cx <= 1 && data.crop.cy >= 0 && data.crop.cy <= 1 ? data.crop : null;
        _setCompleted({
            success: true,
            colorData: Object.assign({}, data.variants[0], crop ? { wallpaperCrop: crop } : {}),
            crop: crop,
            variants: data.variants,
            splashQueries: data.splashQueries ?? [],
            stickerTags: data.stickerTags ?? [],
            wallpaperPath: wallpaperPath
        });
    }
}
