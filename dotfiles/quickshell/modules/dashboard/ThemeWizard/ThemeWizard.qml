import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.services.jobs as Jobs
import qs.config
import qs.components

Item {
    id: root
    anchors.fill: parent
    signal folderOpen(bool isOpen)
    readonly property var paletteData: ThemeDraft.theme ? Color.convertPaletteToArray(ThemeDraft.theme.palette) : Color.paletteData
    readonly property var steps: ["Wallpaper", "Palette", "Splash", "Bar", "Apply"]

    component Dice: IconButton {
        id: dice
        property bool busy
        iconText: ""
        disabled: !ThemeDraft.theme

        Die {
            id: die
            anchors.centerIn: parent
            body: dice.disabled ? Color.palette.base04 : Color.palette.base07
            pip: Color.palette.base00
            accent: Color.palette.base08
        }

        Timer {
            interval: 900
            repeat: true
            running: dice.busy
            triggeredOnStart: true
            onTriggered: {
                die.value = 1 + Math.floor(Math.random() * 6);
                roll.restart();
            }
        }

        NumberAnimation {
            id: roll
            target: die
            property: "rotation"
            from: 0
            to: 360
            duration: 450
            easing.type: Easing.OutBack
        }
    }

    component Status: Text {
        anchors.verticalCenter: parent.verticalCenter
        color: Color.palette.base04
        font.family: AppearanceConfig.font.ui
        font.pixelSize: AppearanceConfig.font.size.sm
    }

    Column {
        id: content
        width: parent.width * 0.8
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 14

        Item {
            id: chips
            anchors.horizontalCenter: parent.horizontalCenter
            width: chipRow.width
            height: chipRow.height
            // Repeater.count can be set before itemAt(0) exists in an asynchronous Loader.
            readonly property Item current: ready ? chipRepeater.itemAt(ThemeDraft.step) : null
            readonly property real toLeft: current?.x ?? 0
            readonly property real toRight: toLeft + (current?.width ?? 0)
            property real leftEdge: toLeft
            property real rightEdge: toRight
            property bool ready: false
            readonly property real restWidth: toRight - toLeft
            readonly property real fillWidth: Math.max(1, rightEdge - leftEdge)
            readonly property real fill: Math.max(0.15, Math.min(1, Math.pow(restWidth / fillWidth, 2)))
            readonly property real surface: height * (0.12 + 0.76 * (1 - fill))
            readonly property real amp: Math.min(4, Math.abs(fillWidth - restWidth) * 0.08)
            readonly property var wave: {
                const points = [];
                for (let i = 0; i <= 24; i++) {
                    const x = leftEdge + fillWidth * i / 24;
                    points.push(Qt.point(x, surface + amp * Math.sin(x / 6 + (leftEdge + rightEdge) / 40)));
                }
                points.push(Qt.point(rightEdge, height), Qt.point(leftEdge, height));
                return points;
            }

            function go(index) {
                const forward = index > ThemeDraft.step;
                const lead = forward ? rightSpring : leftSpring;
                const trail = forward ? leftSpring : rightSpring;
                lead.spring = 1.4;
                lead.damping = 0.3;
                trail.spring = 0.6;
                trail.damping = 0.2;
                ThemeDraft.step = index;
            }

            Component.onCompleted: Qt.callLater(() => ready = true)

            Behavior on leftEdge {
                enabled: chips.ready && chips.rightEdge > 0

                SpringAnimation {
                    id: leftSpring
                    spring: 1.4
                    damping: 0.3
                    epsilon: 0.1
                }
            }

            Behavior on rightEdge {
                enabled: chips.ready && chips.rightEdge > 0

                SpringAnimation {
                    id: rightSpring
                    spring: 1.4
                    damping: 0.3
                    epsilon: 0.1
                }
            }

            component ChipText: Text {
                font.family: AppearanceConfig.font.ui
                font.pixelSize: AppearanceConfig.font.size.sm
                font.weight: Font.DemiBold
            }

            Row {
                id: chipRow
                spacing: 28

                Repeater {
                    id: chipRepeater
                    model: root.steps

                    ChipText {
                        text: (index + 1) + "  " + modelData
                        color: "white"

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: chips.go(index)
                        }
                    }
                }
            }

            // Mask the two colors once, rather than stacking two sets of antialiased glyphs.
            Rectangle {
                id: chipColors
                anchors.fill: chipRow
                visible: false
                layer.enabled: true
                color: Color.palette.base04

                Shape {
                    anchors.fill: parent

                    ShapePath {
                        fillColor: Color.palette.base0D
                        strokeWidth: -1

                        PathPolyline {
                            path: chips.wave
                        }
                    }
                }
            }

            ShaderEffectSource {
                id: chipMask
                sourceItem: chipRow
                hideSource: true
                visible: false
            }

            MultiEffect {
                anchors.fill: chipRow
                source: chipColors
                maskEnabled: true
                maskSource: chipMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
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
            anchors.horizontalCenter: parent.horizontalCenter
            radius: 10
            color: Color.palette.base01
            Component.onCompleted: Qt.callLater(() => contentUnderBorder = true)

            CroppedImage {
                id: wallpaperPreview
                readonly property string wallpaper: ThemeDraft.imagePath || Color.theme.wallpaper || ""
                property string unthumbed: ""
                readonly property bool missing: unthumbed === wallpaper
                anchors.fill: parent
                asynchronous: missing
                crop: (ThemeDraft.imagePath ? ThemeDraft.crop : Color.theme.wallpaperCrop) ?? ({ cx: 0.5, cy: 0.5 })
                source: missing ? wallpaper : wallpaper && `${Quickshell.env("HOME")}/.cache/quickshell/wallpaper-thumbs/${Qt.md5(wallpaper).slice(0, 16)}.jpg`
                opacity: ThemeDraft.imagePath ? 1 : 0.35
                onStatusChanged: if (status === Image.Error && !missing) {
                    const failed = wallpaper;
                    Qt.callLater(() => unthumbed = failed);
                    Quickshell.execDetached([FileConfig.scripts.thumb.replace(/^file:\/\//, ""), failed]);
                }
            }

            MouseArea {
                property point last
                anchors.fill: parent
                enabled: !!ThemeDraft.imagePath
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: mouse => last = Qt.point(mouse.x, mouse.y)
                onPositionChanged: mouse => {
                    ThemeDraft.crop = wallpaperPreview.pan(mouse.x - last.x, mouse.y - last.y);
                    last = Qt.point(mouse.x, mouse.y);
                }
                onReleased: ThemeDraft.save()
            }

            Rectangle {
                visible: ThemeDraft.step === 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                width: Math.min(parent.width - 32, wallpaperStatus.implicitWidth + 24)
                height: wallpaperStatus.implicitHeight + 12
                radius: height / 2
                color: Qt.alpha(Color.palette.base00, 0.88)

                Text {
                    id: wallpaperStatus
                    anchors.centerIn: parent
                    width: parent.width - 24
                    text: ThemeDraft.imagePath ? ThemeDraft.imagePath.split("/").pop() : "Choose an image from your files"
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignHCenter
                    color: Color.palette.base05
                    font.family: AppearanceConfig.font.ui
                    font.pixelSize: AppearanceConfig.font.size.sm
                }
            }

            Column {
                visible: ThemeDraft.step === 1 && ThemeDraft.variants.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.margins: 10
                spacing: 6

                Repeater {
                    model: ThemeDraft.variants

                    Rectangle {
                        width: variantRow.width + 20
                        height: 30
                        radius: 6
                        color: Qt.rgba(Color.palette.base01.r, Color.palette.base01.g, Color.palette.base01.b, 0.85)
                        border.width: index === ThemeDraft.chosen ? 2 : 0
                        border.color: Color.palette.base0D

                        Row {
                            id: variantRow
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
                                width: 34
                                text: ratio.toFixed(1) + ":1"
                                color: ratio >= 4.5 ? Color.palette.base0B : Color.palette.base08
                                font.family: AppearanceConfig.font.ui
                                font.pixelSize: AppearanceConfig.font.size.xs
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ThemeDraft.chosen = index
                        }
                    }
                }
            }

            Row {
                visible: ThemeDraft.step === 2 && ThemeDraft.splashPicks.length > 0
                anchors.centerIn: parent
                spacing: 14

                Repeater {
                    model: ThemeDraft.splashPicks

                    Rectangle {
                        width: 58
                        height: 212
                        radius: 6
                        color: Color.palette.base01
                        border.width: index === ThemeDraft.splashChosen ? 2 : 0
                        border.color: Color.palette.base0D

                        CroppedImage {
                            anchors.fill: parent
                            anchors.margins: 3
                            source: modelData.thumb
                            crop: modelData
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ThemeDraft.splashChosen = index
                        }
                    }
                }
            }

            Column {
                visible: ThemeDraft.step === 3 && ThemeDraft.workspaceOptions.length > 0
                anchors.centerIn: parent
                spacing: 18

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: lampRow.width + 32
                    height: 42
                    radius: 10
                    color: ThemeDraft.theme?.palette.base00 ?? Color.palette.base00

                    TapHandler {
                        onTapped: lampRepeater.itemAt(2).motion.restart()
                    }

                    Row {
                        id: lampRow
                        anchors.centerIn: parent
                        spacing: 24

                        Repeater {
                            id: lampRepeater
                            model: 5

                            WorkspaceIcon {
                                size: 20
                                on: index === 2
                                colors: ThemeDraft.theme?.palette ?? Color.palette
                                workspaces: ({ icon: ThemeDraft.workspaceOptions[ThemeDraft.iconChosen]?.file ?? "", iconOff: ThemeDraft.workspaceOptions[ThemeDraft.iconChosen]?.fileOff ?? "", offColor: "base04", animation: ThemeDraft.workspaceOptions[ThemeDraft.iconChosen]?.animation })
                            }
                        }
                    }
                }

                Grid {
                    columns: Math.max(6, Math.ceil(ThemeDraft.workspaceOptions.length / 2))
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 14

                    Repeater {
                        model: ThemeDraft.workspaceOptions

                        Rectangle {
                            width: 64
                            height: 64
                            radius: 8
                            color: ThemeDraft.theme?.palette.base01 ?? Color.palette.base01
                            border.width: index === ThemeDraft.iconChosen ? 2 : 0
                            border.color: Color.palette.base0D

                            Image {
                                anchors.fill: parent
                                anchors.margins: modelData.fileOff ? 2 : 6
                                source: modelData.file
                                smooth: !modelData.fileOff
                                fillMode: Image.PreserveAspectFit
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ThemeDraft.iconChosen = index
                            }
                        }
                    }
                }
            }
        }

        StackLayout {
            width: parent.width
            height: 48
            currentIndex: ThemeDraft.step

            Row {
                spacing: 16

                FolderButton {
                    id: folderButton
                    disabled: ThemeDraft.busy
                    toolTipContainer: root
                    onOpened: flag => root.folderOpen(flag)
                    onPathAdded: path => ThemeDraft.pick(path)
                }

                AIColorGeneratorButton {
                    id: generateColors
                    wallpaperPath: ThemeDraft.imagePath
                    onPressHeld: Qt.callLater(() => {
                        const save = Jobs.JobManager.enqueueJob("SaveAIColorFile", [null, "/etc/nixos/nix/themes", ThemeDraft.imagePath], "ai-color-save", result => {
                            if (result && result.success)
                                ThemeDraft.savedPath = result.filePath;
                        }, generateColors.lastJobId);
                        if (save !== -1)
                            Jobs.JobManager.enqueueJob("ApplyAIColor", ["", ThemeDraft.imagePath], "ai-color-apply", null, save);
                    })
                    toolTipContainer: root
                }

                Rectangle {
                    id: providers
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property int segmentWidth: Math.ceil(providerMetrics.advanceWidth) + 20
                    width: 2 * segmentWidth + 6
                    height: 34
                    radius: 9
                    color: Color.palette.base01
                    opacity: ThemeDraft.busy ? 0.6 : 1

                    TextMetrics {
                        id: providerMetrics
                        text: "omp · Hy4.1"
                        font.family: AppearanceConfig.font.ui
                        font.pixelSize: AppearanceConfig.font.size.sm
                    }

                    component ProviderLabels: Row {
                        required property color ink

                        Repeater {
                            model: ["Claude", providerMetrics.text]

                            Text {
                                required property string modelData
                                width: providers.segmentWidth
                                height: highlight.height
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: modelData
                                font: providerMetrics.font
                                color: parent.ink
                            }
                        }
                    }

                    ProviderLabels {
                        x: 3
                        y: 3
                        ink: Color.palette.base05
                    }

                    Rectangle {
                        id: highlight
                        x: ThemeDraft.backend === "omp" ? providers.segmentWidth + 3 : 3
                        y: 3
                        width: providers.segmentWidth
                        height: 28
                        radius: 7
                        color: Color.palette.base0D
                        clip: true

                        // Keep the text stationary as the highlight reveals the contrasting ink.
                        ProviderLabels {
                            x: 3 - highlight.x
                            ink: Color.palette.base00
                        }

                        Behavior on x {
                            NumberAnimation {
                                duration: 320
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: AppearanceConfig.transitions.expressiveEffects
                            }
                        }
                    }

                    Row {
                        anchors.centerIn: parent

                        Repeater {
                            model: ["claude", "omp"]

                            MouseArea {
                                required property string modelData
                                width: providers.segmentWidth
                                height: highlight.height
                                enabled: !ThemeDraft.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ThemeDraft.backend = modelData
                            }
                        }
                    }
                }
            }

            Row {
                spacing: 16

                Dice {
                    busy: ThemeDraft.generating
                    tooltip: "Reroll the palettes"
                    toolTipContainer: root
                    onClicked: generateColors.reroll("palette")
                }

                Status {
                    text: ThemeDraft.generating ? `${ThemeDraft.backend === "omp" ? "omp · Hy4.1" : "Claude"} is reading the wallpaper...` : ThemeDraft.theme ? `${ThemeDraft.theme.name} (${ThemeDraft.theme.variant})` : "Generate the theme on the Wallpaper step"
                }
            }

            Row {
                spacing: 16

                Dice {
                    busy: ThemeDraft.searching
                    tooltip: "Reroll the splash art"
                    toolTipContainer: root
                    onClicked: generateColors.reroll("splash")
                }

                Status {
                    text: ThemeDraft.searching ? "Finding splash art..." : ThemeDraft.splashPicks.length ? "Pick the art for the splash panel" : ThemeDraft.theme ? "No splash art found; the current one stays" : "Generate the theme first"
                }
            }

            Row {
                spacing: 16

                Dice {
                    busy: ThemeDraft.stickerSearching || ThemeDraft.pixelDrawing
                    tooltip: "Reroll the workspace icons"
                    toolTipContainer: root
                    onClicked: generateColors.reroll("bar")
                }

                Status {
                    text: ThemeDraft.stickerSearching ? "Finding workspace icons..." : ThemeDraft.workspaceOptions.length ? "Pick an icon (lit = active); tap the bar to replay" + (ThemeDraft.pixelDrawing ? ", drawing more..." : "") : ThemeDraft.pixelDrawing ? "Drawing pixel icons..." : ThemeDraft.theme ? "No icon found; the lamp stays" : "Generate the theme first"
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
                    tooltip: "Save the chosen variant"
                    disabled: ThemeDraft.theme == null

                    onClicked: Jobs.JobManager.enqueueJob("SaveAIColorFile", [ThemeDraft.theme, "/etc/nixos/nix/themes", ThemeDraft.imagePath], "ai-color-save", result => {
                        if (result && result.success)
                            ThemeDraft.savedPath = result.filePath;
                    })
                }

                IconButton {
                    id: applyThemeButton
                    iconName: "dialog-ok-apply"
                    iconSize: 26
                    toolTipContainer: root
                    iconColor: Color.palette.base0B
                    tooltip: "Apply the saved theme"
                    disabled: ThemeDraft.savedPath.length === 0
                    active: ThemeDraft.savedPath.length > 0
                    stateEffectType: "glow"
                    stateActiveColor: Color.palette.base0B
                    onClicked: Color.applyTheme(ThemeDraft.savedPath.split("/").slice(-2)[0], ThemeDraft.imagePath)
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
