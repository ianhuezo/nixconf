import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import qs.config
import qs.services
import qs.components

Scope {
    id: picker
    property bool active: false
    property real reveal: active ? 1 : 0
    property var themes: []
    property string listing: ""
    property string screenName: ""
    Component.onCompleted: lister.running = true

    Behavior on reveal {
        NumberAnimation {
            duration: 450
            easing.type: Easing.Bezier
            easing.bezierCurve: AppearanceConfig.transitions.panelEnter
        }
    }

    function apply(theme) {
        Color.applyTheme(theme.slug, "");
        active = false;
    }

    IpcHandler {
        target: "themes"

        function toggle(): void {
            picker.active = !picker.active;
        }
    }

    onActiveChanged: if (active) {
        screenName = Hyprland.focusedMonitor?.name ?? "";
        lister.running = true;
    }

    Process {
        id: lister
        command: ["sh", "-c", "for f in /etc/nixos/nix/themes/*/theme.json; do w=$(jq -r '.wallpaper // \"\"' \"$f\"); t=; [ -n \"$w\" ] && t=$(\"$0\" \"$w\"); jq -c --arg slug \"$(basename \"$(dirname \"$f\")\")\" --arg thumb \"$t\" '{slug: $slug, name: (.name // $slug), thumb: $thumb, palette: (.palette | [.base00, .base08, .base09, .base0A, .base0B, .base0C, .base0D, .base0E])}' \"$f\"; done", FileConfig.scripts.thumb.replace(/^file:\/\//, "")]
        stdout: StdioCollector {
            onStreamFinished: if (text !== picker.listing) {
                picker.listing = text;
                picker.themes = text.trim().split("\n").filter(line => line).map(line => JSON.parse(line));
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            visible: (picker.active || picker.reveal > 0) && modelData.name === picker.screenName
            onVisibleChanged: if (visible)
                carousel.recenter()
            color: Qt.rgba(0, 0, 0, 0.55 * picker.reveal)
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: visible && picker.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell-themes"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            MouseArea {
                anchors.fill: parent
                onClicked: picker.active = false
            }

            DrawerShape {
                id: drawer
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                edge: "bottom"
                reveal: picker.reveal
                span: Math.min(parent.width - 120, 1180)
                depth: 320
                radius: AppearanceConfig.radius.lg
                fillColor: Color.palette.base00

                MouseArea {
                    anchors.fill: parent
                    onWheel: wheel => wheel.angleDelta.y > 0 ? carousel.decrementCurrentIndex() : carousel.incrementCurrentIndex()
                }

                PathView {
                    id: carousel
                    anchors.fill: parent
                    anchors.topMargin: 30 + drawer.depth * (1 - picker.reveal)
                    anchors.bottomMargin: 16
                    opacity: picker.reveal
                    focus: picker.active
                    model: picker.themes
                    pathItemCount: Math.min(6, count)
                    preferredHighlightBegin: 0.5
                    preferredHighlightEnd: 0.5
                    highlightRangeMode: PathView.StrictlyEnforceRange
                    snapMode: PathView.SnapToItem
                    onCountChanged: Qt.callLater(recenter)
                    function recenter() {
                        currentIndex = Math.max(0, picker.themes.findIndex(theme => theme.name === Color.theme.name));
                        positionViewAtIndex(currentIndex, PathView.SnapPosition);
                    }
                    Keys.onLeftPressed: decrementCurrentIndex()
                    Keys.onRightPressed: incrementCurrentIndex()
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_K || event.key === Qt.Key_H)
                            decrementCurrentIndex();
                        else if (event.key === Qt.Key_J || event.key === Qt.Key_L)
                            incrementCurrentIndex();
                    }
                    Keys.onReturnPressed: picker.apply(picker.themes[currentIndex])
                    Keys.onEscapePressed: picker.active = false

                    readonly property real radiusX: width / 2 - drawer.reach - 130
                    readonly property real radiusY: height * 0.18

                    path: Path {
                        startX: carousel.width / 2
                        startY: carousel.height * 0.24
                        PathAttribute { name: "depth"; value: 0 }
                        PathArc { x: carousel.width / 2; y: carousel.height * 0.6; radiusX: carousel.radiusX; radiusY: carousel.radiusY; direction: PathArc.Counterclockwise }
                        PathAttribute { name: "depth"; value: 1 }
                        PathArc { x: carousel.width / 2; y: carousel.height * 0.24; radiusX: carousel.radiusX; radiusY: carousel.radiusY; direction: PathArc.Counterclockwise }
                        PathAttribute { name: "depth"; value: 0 }
                    }

                    delegate: Column {
                        required property var modelData
                        required property int index
                        readonly property bool current: PathView.isCurrentItem
                        readonly property real depth: PathView.depth ?? 0
                        spacing: 10
                        scale: 0.5 + 0.5 * depth
                        opacity: depth
                        z: depth

                        ClippingRectangle {
                            width: 320
                            height: 180
                            radius: AppearanceConfig.radius.md
                            color: Color.palette.base01
                            border.width: parent.current ? 2 : 0
                            border.color: Color.palette.base09

                            Row {
                                visible: !modelData.thumb

                                Repeater {
                                    model: modelData.palette

                                    Rectangle {
                                        required property string modelData
                                        width: 40
                                        height: 180
                                        color: modelData
                                    }
                                }
                            }

                            Image {
                                anchors.fill: parent
                                source: modelData.thumb
                                sourceSize: Qt.size(640, 360)
                                mipmap: true
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }

                            TapHandler {
                                onTapped: current ? picker.apply(modelData) : carousel.currentIndex = index
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.name + (modelData.name === Color.theme.name ? "  ●" : "")
                            color: current ? Color.palette.base05 : Color.palette.base04
                            opacity: Math.max(0, depth * 3 - 2)
                            font.family: AppearanceConfig.font.ui
                            font.pixelSize: AppearanceConfig.font.size.md
                        }
                    }
                }
            }
        }
    }
}
