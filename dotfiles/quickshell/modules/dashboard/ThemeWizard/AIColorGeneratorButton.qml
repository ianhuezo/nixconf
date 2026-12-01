import qs.components
import QtQuick
import qs.services
import qs.services.jobs as Jobs

IconButton {
    id: root
    iconText: "✨"

    tooltip: "Click: generate 3 variants to choose from" + "\n" + "Hold: generate, save and apply the first one"
    property string wallpaperPath: ""
    loading: queuedJob !== null
    disabled: queuedJob !== null
    signal colorsGenerated(var json)

    pressHoldEnabled: true
    pressHoldDuration: 800
    property var queuedJob: null
    property string lastJobId: ""

    loadingEffectType: "gradient"
    loadingPrimaryColor: Color.palette.base09
    loadingSecondaryColor: Qt.rgba(Color.palette.base09.r, Color.palette.base09.g, Color.palette.base09.b, 0.1)

    active: wallpaperPath.length > 0 && queuedJob === null
    stateEffectType: "glow"
    stateActiveColor: Color.palette.base09

    function generate(chain) {
        if (wallpaperPath.length == 0) {
            console.error("A path must be provided to generate a wallpaper color configuration");
            return;
        }
        const jobId = Jobs.JobManager.enqueueJob("GenerateAIColor", [wallpaperPath], "ai-color-gen", result => {
            if (!root)
                return;
            if (result && result.success)
                root.colorsGenerated(result.variants);
            root.queuedJob = null;
        });
        if (jobId !== -1) {
            root.queuedJob = jobId;
            if (chain)
                root.lastJobId = jobId;
        }
    }

    onClicked: generate(false)
    onPressHeld: generate(true)
}
