pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    readonly property var colorMap: [["bg-tertiary", "11"], ["bg-secondary", "10"], ["bg-primary", "00"], ["bg-elevated", "01"], ["text-normal", "05"], ["text-muted", "04"], ["accent", "0D"], ["ui-border-color", "02"]]

    function updateColors() {
        const vars = colorMap.map(([key, base]) => `  --${key}: ${Color.palette["base" + base]};`).join("\n");
        themeFile.setText(`/**\n * @name Desktop\n * @description ${Color.theme.name}, from the desktop theme\n * @mode ${Color.theme.variant ?? "dark"}\n */\n:root {\n${vars}\n}\n`);
    }

    FileView {
        id: themeFile
        path: Quickshell.env("HOME") + "/.local/share/discord-phoenix/sunbird/themes/desktop.theme.css"
        preload: false
    }
}
