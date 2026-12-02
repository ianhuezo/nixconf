import Quickshell.Hyprland
import QtQuick
import Quickshell
import Qt.labs.platform 1.1
import QtQuick.Effects
import qs.config
import qs.services
import qs.components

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
                transformOrigin: ({ center: Item.Center, bottom: Item.Bottom })[swingAnimation.spec.origin] ?? Item.Top
                rotation: swingAnimation.angle
                scale: swingAnimation.zoom
                opacity: swingAnimation.fade
                transform: [
                    Scale { origin.x: 10; xScale: swingAnimation.squash },
                    Translate { x: swingAnimation.dx; y: swingAnimation.dy }
                ]

                Component.onCompleted: {
                    workspaceRow.registerSwingAnimation(index, swingAnimation);
                }

                WorkspaceIcon {
                    anchors.centerIn: parent
                    size: parent.width
                    on: (index + 1) === activeWsId
                }

                KeyframeMotion {
                    id: swingAnimation
                    spec: Color.theme.workspaces?.animation ?? swing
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
