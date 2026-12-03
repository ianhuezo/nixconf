pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick
import qs.config

Singleton {
    id: root
    property string pending: ""
    property string built: ""

    function updateColors() {
        pending = String(Color.themePath);
        if (!builder.running)
            start();
    }

    function start() {
        built = pending;
        builder.command = [FileConfig.scripts.gtkTheme.replace(/^file:\/\//, ""), built];
        builder.running = true;
    }

    Process {
        id: builder
        onExited: if (root.built !== root.pending)
            root.start()
    }
}
