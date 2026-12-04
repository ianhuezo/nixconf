pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    function updateColors() {
        const p = Color.palette;
        colorsFile.setText(`background-color=${p.base00}80\ntext-color=${p.base05}\nborder-color=${p.base0C}\n\n[urgency=high]\nborder-color=${p.base08}\n`);
    }

    FileView {
        id: colorsFile
        path: Quickshell.env("HOME") + "/.config/mako/colors.conf"
        preload: false
        onSaved: reload.running = true
    }

    Process {
        id: reload
        command: ["makoctl", "reload"]
    }
}
