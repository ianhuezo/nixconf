import Quickshell.Hyprland
import QtQuick
import Quickshell
import Qt.labs.platform 1.1
import QtQuick.Effects
import qs.config
import qs.services

Column {
    id: hyprlandWindowDisplay
    anchors.fill: parent
    spacing: 10
    property int activeWsId: Hyprland.focusedMonitor?.activeWorkspace ? Hyprland.focusedMonitor?.activeWorkspace.id : 1
    property var workspaceMap: {
        let map = {};
        Hyprland.workspaces.values.forEach(w => map[w.id] = w);
        return map;
    }

    // Track current windows

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "workspace") {
                Hyprland.refreshWorkspaces();
                activeWsId = event.data;
                workspaceRow.triggerWorkspaceSwing(event.data);
            }
        }
    }

    // Workspace row at the top
    Row {
        id: workspaceRow
        width: parent.width
        height: parent.height
        spacing: 8
        property var swingAnimations: []
        function registerSwingAnimation(index, animation) {
            swingAnimations[index] = animation;
        }

        // Function to trigger specific animation
        function triggerWorkspaceSwing(workspaceIndex) {
            if (swingAnimations[workspaceIndex - 1]) {
                swingAnimations[workspaceIndex - 1].start();
            }
        }
        Repeater {
            model: Math.max(5, Math.min(5, Object.values(hyprlandWindowDisplay.workspaceMap).length))
            delegate: Rectangle {
                id: lampRect
                width: 20
                height: 20
                color: "transparent"
                transformOrigin: Color.theme.workspaces?.pivot === "center" ? Item.Center : Item.Top

                Component.onCompleted: {
                    workspaceRow.registerSwingAnimation(index, swingAnimation);
                }

                Image {
                    id: lampIcon
                    readonly property bool on: (index + 1) === activeWsId
                    readonly property string off: Color.theme.workspaces?.iconOff ?? ""
                    anchors.centerIn: parent
                    sourceSize: Qt.size(parent.width * 1.5, parent.height * 1.5)
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                    source: on || !off ? (Color.theme.workspaces?.icon ?? FileConfig.icons.workspace) : off
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        colorization: lampIcon.on || lampIcon.off ? 0 : 1
                        colorizationColor: Color.palette[Color.theme.workspaces?.offColor ?? "base08"]
                        brightness: lampIcon.on ? 0.1 : 0
                        shadowEnabled: lampIcon.on || !lampIcon.off
                        shadowColor: lampIcon.on ? Color.palette.base09 : colorizationColor
                        shadowBlur: lampIcon.on ? 1.0 : 0.5
                        shadowOpacity: lampIcon.on ? 1 : 0.5
                    }
                }

                SequentialAnimation {
                    id: swingAnimation
                    loops: 1

                    // Swing to the left
                    NumberAnimation {
                        target: lampRect
                        property: "rotation"
                        from: 0
                        to: -15
                        duration: 200
                        easing.type: Easing.OutQuad
                    }

                    // Swing back to center
                    NumberAnimation {
                        target: lampRect
                        property: "rotation"
                        from: -15
                        to: 0
                        duration: 250
                        easing.type: Easing.InOutQuad
                    }

                    // Swing to the right
                    NumberAnimation {
                        target: lampRect
                        property: "rotation"
                        from: 0
                        to: 15
                        duration: 200
                        easing.type: Easing.OutQuad
                    }

                    // Swing back to center and settle
                    NumberAnimation {
                        target: lampRect
                        property: "rotation"
                        from: 15
                        to: 0
                        duration: 250
                        easing.type: Easing.InOutQuad
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        Hyprland.dispatch("workspace " + (index + 1));
                        swingAnimation.start(); // Start the swing animation
                    }
                }
            }
        }
    }
}
