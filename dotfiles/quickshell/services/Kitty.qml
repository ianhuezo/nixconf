pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    readonly property var colorMap: [["foreground", "05"], ["background", "00"], ["color0", "03"], ["color8", "03"], ["color1", "08"], ["color9", "12"], ["color2", "0C"], ["color10", "15"], ["color3", "09"], ["color11", "09"], ["color4", "0D"], ["color12", "16"], ["color5", "0E"], ["color13", "17"], ["color6", "0C"], ["color14", "15"], ["color7", "05"], ["color15", "05"], ["cursor", "05"], ["cursor_text_color", "00"], ["selection_background", "03"], ["url_color", "0B"], ["active_border_color", "0D"], ["inactive_border_color", "00"], ["bell_border_color", "09"], ["active_tab_foreground", "0D"], ["active_tab_background", "00"], ["inactive_tab_foreground", "04"], ["inactive_tab_background", "00"], ["tab_bar_background", "00"]]

    function updateColors() {
        colorsFile.setText(colorMap.map(([key, base]) => `${key} ${Color.palette["base" + base]}`).join("\n") + "\nselection_foreground none\n");
    }

    FileView {
        id: colorsFile
        path: Quickshell.env("HOME") + "/.config/kitty/current-colors.conf"
        preload: false
        onSaved: reload.running = true
    }

    Process {
        id: reload
        command: ["pkill", "-USR1", "-x", "kitty"]
    }
}
