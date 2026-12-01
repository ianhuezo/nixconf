import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.services.jobs as Jobs
import qs.config
import qs.components

Item {
    id: root
    anchors.fill: parent
    signal folderOpen(bool isOpen)
    property string imagePath: ""
    property var paletteData: Color.paletteData
    property var aiGeneratedTheme: null
    property var variants: []
    property int chosen: 0
    property int step: 0
    readonly property var steps: ["Wallpaper", "Palette", "Apply"]

    function choose(i) {
        chosen = i;
        aiGeneratedTheme = variants[i];
        paletteData = Color.convertPaletteToArray(variants[i].palette);
    }

    Column {
        id: content
        width: parent.width * 0.8
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 14

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 28

            Repeater {
                model: root.steps

                Text {
                    text: (index + 1) + "  " + modelData
                    color: index === root.step ? Color.palette.base0D : Color.palette.base04
                    font.family: AppearanceConfig.font.ui
                    font.pixelSize: AppearanceConfig.font.size.sm
                    font.bold: index === root.step

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.step = index
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: swatches.height + 20
            radius: 8
            color: Color.palette.base03

            Grid {
                id: swatches
                anchors.centerIn: parent
                columns: 8
                spacing: 10

                Repeater {
                    model: root.paletteData

                    Rectangle {
                        id: colorRect
                        width: 15
                        height: 15
                        color: modelData.color
                        radius: AppearanceConfig.calculateRadius(width, height, 'round')
                        border.width: 1
                        border.color: Color.getBorderColor(colorRect.color)

                        property bool hovered: false

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: colorRect.hovered = true
                            onExited: colorRect.hovered = false
                        }

                        Rectangle {
                            id: tooltip
                            width: tooltipText.width + 16
                            height: tooltipText.height + 12
                            color: Color.palette.base01
                            border.color: Color.palette.base03
                            border.width: 1
                            radius: 6
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.top
                            anchors.bottomMargin: 8
                            visible: colorRect.hovered
                            opacity: colorRect.hovered ? 1.0 : 0.0

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 200
                                    easing.type: Easing.InOutQuad
                                }
                            }

                            Text {
                                id: tooltipText
                                anchors.centerIn: parent
                                text: modelData.name + "\n" + colorRect.color.toString().toUpperCase()
                                color: Color.palette.base05
                                font.pixelSize: 11
                                horizontalAlignment: Text.AlignHCenter
                            }

                            Rectangle {
                                width: 8
                                height: 8
                                color: tooltip.color
                                rotation: 45
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.bottom
                                anchors.topMargin: -4
                            }
                        }
                    }
                }
            }
        }

        ClippingRectangle {
            width: parent.width
            height: 220
            radius: 10
            color: Color.palette.base01

            Image {
                anchors.fill: parent
                mipmap: true
                fillMode: Image.PreserveAspectCrop
                source: root.imagePath || Color.theme.wallpaper || ""
                opacity: root.imagePath ? 1 : 0.35
            }

            Text {
                anchors.centerIn: parent
                visible: !root.imagePath
                text: "Pick a wallpaper to start"
                color: Color.palette.base05
                font.family: AppearanceConfig.font.ui
                font.pixelSize: AppearanceConfig.font.size.md
            }

            Column {
                visible: root.step === 1 && root.variants.length > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                spacing: 6

                Repeater {
                    model: root.variants

                    Rectangle {
                        width: parent.width
                        height: 30
                        radius: 6
                        color: Qt.rgba(Color.palette.base01.r, Color.palette.base01.g, Color.palette.base01.b, 0.85)
                        border.width: index === root.chosen ? 2 : 0
                        border.color: Color.palette.base0D

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 10
                            spacing: 5

                            Text {
                                width: 130
                                elide: Text.ElideRight
                                text: modelData.name
                                color: Color.palette.base05
                                font.family: AppearanceConfig.font.ui
                                font.pixelSize: AppearanceConfig.font.size.sm
                            }

                            Repeater {
                                model: Color.convertPaletteToArray(modelData.palette).slice(0, 16)

                                Rectangle {
                                    width: 11
                                    height: 11
                                    radius: 6
                                    color: modelData.color
                                }
                            }

                            Text {
                                readonly property real ratio: Color.contrast(modelData.palette.base05, modelData.palette.base00)
                                text: ratio.toFixed(1) + ":1"
                                color: ratio >= 4.5 ? Color.palette.base0B : Color.palette.base08
                                font.family: AppearanceConfig.font.ui
                                font.pixelSize: AppearanceConfig.font.size.xs
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.choose(index)
                        }
                    }
                }
            }
        }

        StackLayout {
            width: parent.width
            height: 48
            currentIndex: root.step

            Row {
                spacing: 16

                FolderButton {
                    id: folderButton
                    toolTipContainer: root
                    onOpened: flag => root.folderOpen(flag)
                    onPathAdded: path => {
                        root.imagePath = path;
                        root.step = 1;
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.imagePath ? root.imagePath.split("/").pop() : "Choose an image from your files"
                    color: Color.palette.base04
                    font.family: AppearanceConfig.font.ui
                    font.pixelSize: AppearanceConfig.font.size.sm
                }
            }

            Row {
                spacing: 16

                AIColorGeneratorButton {
                    id: generateColors
                    wallpaperPath: root.imagePath
                    toolTipContainer: root
                    onColorsGenerated: list => {
                        root.variants = list;
                        root.choose(0);
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.aiGeneratedTheme ? `${root.aiGeneratedTheme.name} (${root.aiGeneratedTheme.variant})` : generateColors.queuedJob ? "Claude is reading the wallpaper..." : root.imagePath ? "Generate a palette from this wallpaper" : "Pick a wallpaper first"
                    color: Color.palette.base04
                    font.family: AppearanceConfig.font.ui
                    font.pixelSize: AppearanceConfig.font.size.sm
                }
            }

            Row {
                spacing: 16

                IconButton {
                    id: saveJsonButton
                    iconName: "document-save-as"
                    iconSize: 26
                    toolTipContainer: root
                    iconColor: Color.palette.base04
                    tooltip: "Click: Save Now" + "\n" + "Hold: Queue Save"
                    disabled: root.aiGeneratedTheme == null && generateColors.queuedJob == null
                    property string savedThemePath: ""
                    pressHoldEnabled: true
                    pressHoldDuration: 800
                    property var queuedJob: null
                    property string lastJobId: ""
                    loading: queuedJob !== null

                    function saved(result) {
                        if (result && result.success)
                            savedThemePath = result.filePath;
                        queuedJob = null;
                    }

                    onClicked: {
                        if (root.aiGeneratedTheme)
                            Jobs.JobManager.enqueueJob("SaveAIColorFile", [root.aiGeneratedTheme, "/etc/nixos/nix/themes", root.imagePath], "ai-color-save", saved);
                    }

                    onPressHeld: {
                        const jobId = Jobs.JobManager.enqueueJob("SaveAIColorFile", [null, "/etc/nixos/nix/themes", root.imagePath], "ai-color-save", saved, generateColors.lastJobId || "");
                        if (jobId !== -1) {
                            queuedJob = jobId;
                            lastJobId = jobId;
                        }
                    }
                }

                IconButton {
                    id: applyThemeButton
                    iconName: "dialog-ok-apply"
                    iconSize: 26
                    toolTipContainer: root
                    iconColor: Color.palette.base0B
                    tooltip: "Click: Apply Now" + "\n" + "Hold: Queue Apply"
                    disabled: saveJsonButton.savedThemePath.length === 0 && saveJsonButton.queuedJob == null
                    pressHoldEnabled: true
                    pressHoldDuration: 800
                    property var queuedJob: null
                    loading: queuedJob !== null
                    active: saveJsonButton.savedThemePath.length > 0
                    stateEffectType: "glow"
                    stateActiveColor: Color.palette.base0B

                    onClicked: {
                        if (saveJsonButton.savedThemePath.length > 0)
                            Color.applyTheme(saveJsonButton.savedThemePath.split("/").slice(-2)[0], root.imagePath);
                    }

                    onPressHeld: {
                        const jobId = Jobs.JobManager.enqueueJob("ApplyAIColor", ["", root.imagePath], "ai-color-apply", () => queuedJob = null, saveJsonButton.lastJobId || "");
                        if (jobId !== -1)
                            queuedJob = jobId;
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.parent.width - 120
                    wrapMode: Text.WordWrap
                    text: "Live: bar, kitty, neovim, mako, borders, wallpaper. On rebuild: GTK, hyprlock, case RGB."
                    color: Color.palette.base04
                    font.family: AppearanceConfig.font.ui
                    font.pixelSize: AppearanceConfig.font.size.xs
                }
            }
        }
    }
}
