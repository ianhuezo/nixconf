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
            }
        }
    }

    // Workspace row at the top
    Row {
        id: workspaceRow
        width: parent.width
        height: parent.height
        spacing: 8
        Repeater {
            model: Math.max(5, Math.min(5, Object.values(hyprlandWindowDisplay.workspaceMap).length))
            delegate: WorkspaceIcon {
                id: icon
                size: 20
                on: (index + 1) === activeWsId

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        Hyprland.dispatch("workspace " + (index + 1));
                        icon.motion.start();
                    }
                }
            }
        }
    }
}
