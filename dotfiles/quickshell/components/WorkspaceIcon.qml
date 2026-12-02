import QtQuick
import QtQuick.Effects
import qs.config
import qs.services

Image {
    id: root
    property bool on: false
    property real size: 20
    property var workspaces: Color.theme.workspaces ?? {}
    property var colors: Color.palette
    readonly property string off: workspaces.iconOff ?? ""
    sourceSize: Qt.size(size * 1.5, size * 1.5)
    fillMode: Image.PreserveAspectFit
    mipmap: true
    source: on || !off ? (workspaces.icon ?? FileConfig.icons.workspace) : off
    layer.enabled: true
    layer.effect: MultiEffect {
        colorization: root.on || root.off ? 0 : 1
        colorizationColor: root.colors[root.workspaces.offColor ?? "base08"]
        brightness: root.on ? 0.1 : 0
        shadowEnabled: root.on || !root.off
        shadowColor: root.on ? root.colors.base09 : colorizationColor
        shadowBlur: root.on ? 1.0 : 0.5
        shadowOpacity: root.on ? 1 : 0.5
    }
}
