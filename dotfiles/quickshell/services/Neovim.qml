pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    function updateColors() {
        const palette = {};
        for (const key of Color.baseKeys.slice(0, 16))
            palette[key] = Color.palette[key].toString();
        paletteFile.setText(JSON.stringify(palette));
    }

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.config/nvim/palette.json"
        preload: false
    }
}
