import QtQuick

Item {
    id: root
    property alias source: image.source
    property var crop: null
    clip: true

    Image {
        id: image
        readonly property real zoom: root.crop?.zoom ?? 1
        asynchronous: true
        sourceSize.height: root.height * zoom
        fillMode: root.crop ? Image.Stretch : Image.PreserveAspectCrop
        height: root.height * zoom
        width: root.crop ? height * implicitWidth / Math.max(1, implicitHeight) : root.width
        x: root.crop ? Math.min(0, Math.max(root.width - width, root.width / 2 - root.crop.cx * width)) : 0
        y: root.crop ? Math.min(0, Math.max(root.height - height, root.height / 2 - root.crop.cy * height)) : 0
    }
}
