import qs.components
import QtQuick
import qs.services
import qs.services.jobs as Jobs

IconButton {
    id: root
    iconText: "✨"

    tooltip: "Click: generate the theme (3 palettes, splash art, workspace icons)" + "\n" + "Hold: generate, save and apply the first one"
    property string wallpaperPath: ""
    loading: ThemeDraft.generating
    disabled: ThemeDraft.busy || !wallpaperPath

    pressHoldEnabled: true
    pressHoldDuration: 800
    property string lastJobId: ""

    loadingEffectType: "gradient"
    loadingPrimaryColor: Color.palette.base09
    loadingSecondaryColor: Qt.rgba(Color.palette.base09.r, Color.palette.base09.g, Color.palette.base09.b, 0.1)

    active: wallpaperPath.length > 0 && !ThemeDraft.generating
    stateEffectType: "glow"
    stateActiveColor: Color.palette.base09

    function generate(full) {
        const jobId = Jobs.JobManager.enqueueJob("GenerateAIColor", [wallpaperPath, ThemeDraft.backend], "ai-color-gen", result => {
            ThemeDraft.generating = false;
            if (!result?.success)
                return;
            ThemeDraft.variants = result.variants;
            ThemeDraft.chosen = 0;
            ThemeDraft.splashQueries = result.splashQueries;
            ThemeDraft.stickerTags = result.stickerTags;
            if (full) {
                ThemeDraft.splashPicks = [];
                ThemeDraft.stickerPicks = [];
                ThemeDraft.pixelPicks = [];
                if (result.crop)
                    ThemeDraft.crop = result.crop;
            }
        });
        if (jobId === -1)
            return;
        ThemeDraft.generating = true;
        if (full) {
            ThemeDraft.step = 1;
            ThemeDraft.iconChosen = 0;
            lastJobId = search("pixel", search("sticker", search("splash", jobId)));
        } else if (ThemeDraft.pixelPicks[0]?.on) {
            search("pixel", jobId, { icons: ThemeDraft.pixelPicks });
        }
    }

    function search(mode, after, input) {
        const busy = { splash: "searching", sticker: "stickerSearching", pixel: "pixelDrawing" }[mode];
        ThemeDraft[busy] = true;
        return Jobs.JobManager.enqueueJob("ArtSearch", [mode, input, ThemeDraft.backend], mode + "-search", result => {
            ThemeDraft[busy] = false;
            if (!result?.picks?.length)
                return;
            ThemeDraft[mode + "Picks"] = result.picks;
            if (mode === "splash")
                ThemeDraft.splashChosen = 0;
        }, after);
    }

    function reroll(page) {
        if ({ palette: ThemeDraft.generating, splash: ThemeDraft.searching, bar: ThemeDraft.stickerSearching || ThemeDraft.pixelDrawing }[page])
            return;
        if (page === "palette")
            return generate(false);
        const input = { wallpaperPath: wallpaperPath, variants: ThemeDraft.variants, colorData: ThemeDraft.variants[ThemeDraft.chosen], splashQueries: ThemeDraft.splashQueries, stickerTags: ThemeDraft.stickerTags, reroll: true };
        if (page === "splash")
            return search("splash", "", input);
        ThemeDraft.iconChosen = 0;
        search("sticker", "", input);
        search("pixel", "", input);
    }

    onClicked: generate(true)
    onPressHeld: generate(true)
}
