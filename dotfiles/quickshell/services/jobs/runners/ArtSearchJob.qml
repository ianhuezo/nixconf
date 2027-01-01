import QtQuick
import qs.config
import ".." as Jobs

Jobs.BaseJob {
    id: job

    // Snapshot the provider when queued, including standalone rerolls.
    readonly property string backend: args[2] ?? "claude"
    readonly property string mode: args.length > 0 ? args[0] : "splash"
    readonly property var input: Object.assign({}, dependencyResult ?? {}, args[1] ?? {})
    readonly property var queries: (mode === "pixel" ? input.variants : mode === "sticker" ? input.stickerTags : input.splashQueries) ?? []
    readonly property var palette: input.colorData?.palette ?? {}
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
            Object.assign(pick, input.colorData?.workspace ? {} : { workspace: { file: picks[0].files[0].on, fileOff: picks[0].files[0].off, animation: picks[0].animation } });
        else if (picks.length)
            pick[mode === "sticker" ? "workspace" : "splash"] = picks[0];
        _setCompleted(Object.assign({}, dependencyResult ?? {}, {
            success: true,
            picks: picks,
            colorData: Object.assign({}, input.colorData ?? {}, pick)
        }));
    }

    function execute() {
        if (!queries.length)
            return finish();
        const script = mode === "pixel" ? FileConfig.scripts.pixelIcons : FileConfig.scripts.artSearch;
        const command = [script.replace(/^file:\/\//, ""), backend];
        if (mode === "pixel")
            command.push(input.wallpaperPath ?? "", JSON.stringify(queries), input.icons ? JSON.stringify(input.icons) : "");
        else
            command.push(mode, input.colorData?.variant ?? "dark", [palette.base00, palette.base0D, palette.base0E, palette.base08].join(" "), input.wallpaperPath ?? "", input.reroll ? "random" : "relevance", ...queries);
        const search = _createProcess(command, data => output += data, data => console.log(mode, data.trim()), code => {
            if (code !== 0)
                return _setFailed(`${backend} ${mode} generation failed (exit ${code})`);
            finish();
        });
        search.running = true;
    }
}
