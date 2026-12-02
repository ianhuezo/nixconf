import QtQuick
import QtQuick.Effects
import qs.config
import qs.services

Item {
    id: root
    property bool on: false
    property real size: 20
    property var workspaces: Color.theme.workspaces ?? {}
    property var colors: Color.palette
    property alias motion: motion
    readonly property bool custom: !!workspaces.icon
    readonly property string off: workspaces.iconOff ?? ""
    readonly property string file: on || !off ? (workspaces.icon ?? FileConfig.icons.workspace) : off
    readonly property point pivot: ({ center: Qt.point(size / 2, size / 2), bottom: Qt.point(size / 2, size), left: Qt.point(0, size / 2), right: Qt.point(size, size / 2) })[motion.spec.origin] ?? Qt.point(size / 2, 0)
    width: size
    height: size
    opacity: motion.fade
    transform: [
        Scale { origin.x: root.pivot.x; origin.y: root.pivot.y; xScale: motion.zoom * motion.squash; yScale: motion.zoom * motion.stretch },
        Rotation { origin.x: root.pivot.x; origin.y: root.pivot.y; angle: motion.angle },
        Translate { x: motion.dx; y: motion.dy }
    ]
    onOnChanged: on ? motion.restart() : motion.loops < 0 ? motion.stop() : null
    onWorkspacesChanged: if (on) Qt.callLater(motion.restart)
    Component.onCompleted: if (on) motion.start()

    KeyframeMotion {
        id: motion
        spec: root.workspaces.animation ?? (root.custom ? hop : swing)
        speed: ShellConf.get("workspaces", "animation_speed", 1)
        amplitude: ShellConf.get("workspaces", "animation_scale", 1)
    }

    Image {
        readonly property real fit: root.custom ? Math.min(1, root.size * 0.8 / Math.max(implicitWidth, implicitHeight, 1)) : 1
        anchors.centerIn: parent
        width: implicitWidth * fit
        height: implicitHeight * fit
        sourceSize: root.custom ? undefined : Qt.size(root.size * 1.5, root.size * 1.5)
        fillMode: Image.PreserveAspectFit
        mipmap: true
        source: root.file && root.file + (root.workspaces.icon ? "?" + Color.loads : "")
        layer.enabled: true
        layer.effect: MultiEffect {
            colorization: root.on ? 0 : 1
            colorizationColor: root.colors[root.workspaces.offColor ?? "base08"]
            brightness: root.on ? 0.1 : 0
            shadowEnabled: true
            shadowColor: root.on ? root.colors.base09 : colorizationColor
            shadowBlur: root.on ? 1.0 : 0.5
            shadowOpacity: root.on ? 1 : 0.5
        }
    }
}
