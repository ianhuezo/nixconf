import qs.components
import QtQuick
import qs.services
import qs.services.jobs as Jobs

IconButton {
    id: root
    iconText: "✨"

    tooltip: "Click: generate 3 variants to choose from" + "\n" + "Hold: generate, save and apply the first one"
    property string wallpaperPath: ""
    loading: ThemeDraft.generating
    disabled: ThemeDraft.generating

    pressHoldEnabled: true
    pressHoldDuration: 800
    property string lastJobId: ""

    loadingEffectType: "gradient"
    loadingPrimaryColor: Color.palette.base09
    loadingSecondaryColor: Qt.rgba(Color.palette.base09.r, Color.palette.base09.g, Color.palette.base09.b, 0.1)

    active: wallpaperPath.length > 0 && !ThemeDraft.generating
    stateEffectType: "glow"
    stateActiveColor: Color.palette.base09

    function generate() {
        if (wallpaperPath.length == 0) {
            console.error("A path must be provided to generate a wallpaper color configuration");
            return;
        }
        const jobId = Jobs.JobManager.enqueueJob("GenerateAIColor", [wallpaperPath], "ai-color-gen", result => {
            ThemeDraft.generating = false;
            ThemeDraft.searching = !!(result && result.success);
            ThemeDraft.stickerSearching = ThemeDraft.searching;
            ThemeDraft.pixelDrawing = ThemeDraft.searching;
            if (result && result.success) {
                ThemeDraft.variants = result.variants;
                ThemeDraft.chosen = 0;
                ThemeDraft.splashQueries = result.splashQueries;
                ThemeDraft.stickerTags = result.stickerTags;
                ThemeDraft.iconChosen = 0;
            }
        });
        if (jobId !== -1) {
            ThemeDraft.generating = true;
            const splash = Jobs.JobManager.enqueueJob("ArtSearch", ["splash"], "splash-search", result => {
                ThemeDraft.searching = false;
                ThemeDraft.splashPicks = result.picks;
                ThemeDraft.splashChosen = 0;
            }, jobId);
            const sticker = Jobs.JobManager.enqueueJob("ArtSearch", ["sticker"], "sticker-search", result => {
                ThemeDraft.stickerSearching = false;
                ThemeDraft.stickerPicks = result.picks;
            }, splash);
            lastJobId = Jobs.JobManager.enqueueJob("ArtSearch", ["pixel"], "pixel-icons", result => {
                ThemeDraft.pixelDrawing = false;
                ThemeDraft.pixelPicks = result.picks;
            }, sticker);
        }
    }

    onClicked: generate()
    onPressHeld: generate()
}
