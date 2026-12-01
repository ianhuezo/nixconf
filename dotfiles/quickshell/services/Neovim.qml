pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    function updateColors() {
        const palette = {};
        for (let i = 0; i < 16; i++) {
            const key = "base0" + i.toString(16).toUpperCase();
            palette[key] = Color.palette[key].toString();
        }
        paletteFile.setText(JSON.stringify(palette));
    }

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.config/nvim/palette.json"
        preload: false
    }
}
