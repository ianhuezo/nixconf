import QtQuick
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Expected args: [mode] ("splash" or "sticker"); chained after GenerateAIColor or another ArtSearch
    readonly property string mode: args.length > 0 ? args[0] : "splash"
    readonly property var queries: (mode === "sticker" ? dependencyResult?.stickerTags : dependencyResult?.splashQueries) ?? []
    readonly property var palette: dependencyResult?.colorData?.palette ?? {}
    property string output: ""

    jobName: mode === "sticker" ? "Find Workspace Icon" : "Find Splash Art"
    notificationIcon: "image-x-generic"

    function finish() {
        let picks = [];
        try {
            picks = JSON.parse(output);
        } catch (e) {
            console.warn("Art search returned no picks:", mode);
        }
        const pick = {};
        if (picks.length)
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
        const search = _createProcess([FileConfig.scripts.artSearch.replace(/^file:\/\//, ""), mode, dependencyResult?.colorData?.variant ?? "dark", [palette.base00, palette.base0D, palette.base0E, palette.base08].join(" ")].concat(queries), data => output += data, null, () => finish());
        search.running = true;
    }
}
