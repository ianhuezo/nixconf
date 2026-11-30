import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.components

PanelWindow {
    id: root

    required property string modelData
    readonly property var definition: mascot.definition
    readonly property var edges: definition.anchors ?? ({ bottom: 60, right: 120 })
    readonly property bool desktopVisible: (Hyprland.monitorFor(screen)?.activeWorkspace?.toplevels.values.length ?? 0) === 0
    readonly property var targetScreen: Quickshell.screens.find(s => s.name === (root.definition.screen ?? Quickshell.screens[0]?.name)) ?? null

    screen: targetScreen ?? Quickshell.screens[0]
    visible: mascot.source !== "" && targetScreen !== null
    implicitWidth: definition.size?.[0] ?? 200
    implicitHeight: definition.size?.[1] ?? 200
    color: "transparent"
    mask: Region {}

    anchors {
        top: root.edges.top !== undefined
        bottom: root.edges.bottom !== undefined
        left: root.edges.left !== undefined
        right: root.edges.right !== undefined
    }

    margins {
        top: root.edges.top ?? 0
        bottom: root.edges.bottom ?? 0
        left: root.edges.left ?? 0
        right: root.edges.right ?? 0
    }

    WlrLayershell.namespace: "quickshell-mascot"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.exclusiveZone: 0

    Mascot {
        id: mascot

        anchors.fill: parent
        name: root.modelData
        active: root.desktopVisible
    }
}
