//@ pragma IconTheme Tela-dark

import Quickshell
import QtQuick
import qs.services
import "modules/bar"
import "modules/dashboard"
import "modules/workspace_preview"
import "modules/screenshots"
import "modules/weather"
import "modules/mascot"
import "modules/theme_picker"

ShellRoot {
    Bar {}
    Dashboard {}
    PreviewPopup {}
    Screenshots {}
    Weather {}
    Mascots {}
    ThemePicker {}
}
