import QtQuick
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Expected args: [queries]; normally chained after GenerateAIColor
    property var queries: dependencyResult?.splashQueries ?? (args.length > 0 ? args[0] : [])
    property string output: ""
    readonly property var palette: dependencyResult?.colorData?.palette ?? {}

    jobName: "Find Splash Art"
    notificationIcon: "image-x-generic"

    function finish() {
        let picks = [];
        try {
            picks = JSON.parse(output);
        } catch (e) {
            console.warn("Splash search returned no picks");
        }
        _setCompleted({
            success: true,
            picks: picks,
            colorData: Object.assign({}, dependencyResult?.colorData ?? {}, picks.length ? { splash: picks[0] } : {}),
            wallpaperPath: dependencyResult?.wallpaperPath ?? ""
        });
    }

    function execute() {
        if (!queries || !queries.length)
            return finish();
        const search = _createProcess([FileConfig.scripts.artSearch.replace(/^file:\/\//, ""), "splash", dependencyResult?.colorData?.variant ?? "dark", [palette.base00, palette.base0D, palette.base0E, palette.base08].join(" ")].concat(queries), data => output += data, null, () => finish());
        search.running = true;
    }
}
