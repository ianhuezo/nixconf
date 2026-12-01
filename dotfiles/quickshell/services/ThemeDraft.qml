pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root
    readonly property string dir: "/tmp/theme-wizard"
    readonly property var keys: ["imagePath", "variants", "chosen", "step", "savedPath", "splashQueries", "splashPicks", "splashChosen"]
    property string imagePath: ""
    property var variants: []
    property var splashQueries: []
    property var splashPicks: []
    property int splashChosen: 0
    property int chosen: 0
    property int step: 0
    property string savedPath: ""
    property bool generating: false
    property bool searching: false
    property bool restored: false
    readonly property var theme: variants.length ? Object.assign({}, variants[chosen], splashPicks.length ? { splash: splashPicks[splashChosen] } : {}) : null

    function pick(path) {
        imagePath = path;
        variants = [];
        splashQueries = [];
        splashPicks = [];
        chosen = 0;
        savedPath = "";
        step = 1;
    }

    function save() {
        if (!restored)
            return;
        const draft = {};
        for (const key of keys)
            draft[key] = root[key];
        file.setText(JSON.stringify(draft));
    }

    onImagePathChanged: Qt.callLater(save)
    onVariantsChanged: Qt.callLater(save)
    onSplashQueriesChanged: Qt.callLater(save)
    onSplashPicksChanged: Qt.callLater(save)
    onSplashChosenChanged: Qt.callLater(save)
    onChosenChanged: Qt.callLater(save)
    onStepChanged: Qt.callLater(save)
    onSavedPathChanged: Qt.callLater(save)

    Component.onCompleted: {
        try {
            const draft = JSON.parse(file.text());
            for (const key of keys)
                root[key] = draft[key] ?? root[key];
        } catch (e) {}
        restored = true;
    }

    Process {
        running: true
        command: ["mkdir", "-p", root.dir]
    }

    FileView {
        id: file
        path: root.dir + "/draft.json"
        printErrors: false
        blockAllReads: true
    }
}
