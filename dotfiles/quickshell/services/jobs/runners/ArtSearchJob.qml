import QtQuick
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Expected args: [mode] ("splash", "sticker" or "pixel"); chained after GenerateAIColor or another ArtSearch
    readonly property string mode: args.length > 0 ? args[0] : "splash"
    readonly property var queries: (mode === "pixel" ? dependencyResult?.variants : mode === "sticker" ? dependencyResult?.stickerTags : dependencyResult?.splashQueries) ?? []
    readonly property var palette: dependencyResult?.colorData?.palette ?? {}
    property string output: ""

    jobName: mode === "pixel" ? "Draw Workspace Icons" : mode === "sticker" ? "Find Workspace Icon" : "Find Splash Art"
    notificationIcon: "image-x-generic"

    function finish() {
        let picks = [];
        try {
            picks = JSON.parse(output);
        } catch (e) {
            console.warn("Art search returned no picks:", mode);
        }
        const pick = {};
        if (picks.length && mode === "pixel")
            Object.assign(pick, dependencyResult?.colorData?.workspace ? {} : { workspace: { file: picks[0].files[0].on, fileOff: picks[0].files[0].off, animation: picks[0].animation } });
        else if (picks.length)
            pick[mode === "sticker" ? "workspace" : "splash"] = picks[0];
        _setCompleted(Object.assign({}, dependencyResult ?? {}, {
            success: true,
            picks: picks,
            colorData: Object.assign({}, dependencyResult?.colorData ?? {}, pick)
        }));
    }

    function execute() {
        if (!queries.length)
            return finish();
        const command = mode === "pixel" ? [FileConfig.scripts.pixelIcons.replace(/^file:\/\//, ""), dependencyResult?.wallpaperPath ?? "", JSON.stringify(queries)] : [FileConfig.scripts.artSearch.replace(/^file:\/\//, ""), mode, dependencyResult?.colorData?.variant ?? "dark", [palette.base00, palette.base0D, palette.base0E, palette.base08].join(" "), dependencyResult?.wallpaperPath ?? ""].concat(queries);
        const search = _createProcess(command, data => output += data, null, () => finish());
        search.running = true;
    }
}
