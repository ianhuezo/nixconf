import Quickshell
import Quickshell.Io
import QtQuick

Item {
    id: root

    property string name
    property bool active: true
    property var definition: ({})
    readonly property string directory: Qt.resolvedUrl("../mascots/" + name + "/").toString()
    readonly property string source: resolve(definition.source ?? "")
    readonly property bool is3d: /\.(glb|gltf|vrm)$/i.test(source)

    function resolve(path) {
        if (!path)
            return "";
        if (path.startsWith("/"))
            return "file://" + path;
        if (path.startsWith("~/"))
            return "file://" + Quickshell.env("HOME") + path.slice(1);
        return directory + path;
    }

    onNameChanged: definition = ({})

    FileView {
        path: root.name ? decodeURIComponent(root.directory.replace(/^file:\/\//, "")) + "mascot.json" : ""
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.definition = JSON.parse(text());
            } catch (error) {
                console.warn("Mascot:", root.name + "/mascot.json is not valid JSON:", error);
            }
        }
    }

    AnimatedImage {
        anchors.fill: parent
        visible: !root.is3d
        source: root.is3d ? "" : root.source
        playing: true
        paused: !root.active
        cache: false
        fillMode: Image.PreserveAspectFit
        smooth: true
        speed: root.definition.speed ?? 1
    }

    Loader {
        anchors.fill: parent
        active: root.is3d
        asynchronous: true
        source: "MascotModel.qml"
        onLoaded: item.host = root
    }
}
