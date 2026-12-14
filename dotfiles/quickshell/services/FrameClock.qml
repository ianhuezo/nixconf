pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    property int tick: 0

    Timer {
        interval: 16
        repeat: true
        running: true
        onTriggered: root.tick++
    }
}
