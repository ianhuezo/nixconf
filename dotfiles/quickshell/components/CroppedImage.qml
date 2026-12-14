import QtQuick

Item {
    id: root
    property alias source: image.source
    property alias status: image.status
    property alias asynchronous: image.asynchronous
    property var crop: null
    clip: true

    function pan(dx, dy) {
        const clamp = (v, s) => Math.min(Math.max(v, s / 2), 1 - s / 2);
        return { cx: clamp((crop?.cx ?? 0.5) - dx / image.width, width / image.width), cy: clamp((crop?.cy ?? 0.5) - dy / image.height, height / image.height) };
    }

    Image {
        id: image
        property real aspect: 1
        property bool measured: false
        readonly property real zoom: root.crop ? Math.max(root.crop.zoom ?? 1, root.width / Math.max(1, root.height * aspect)) : 1
        onSourceChanged: measured = false
        onStatusChanged: if (status === Image.Ready && !measured)
            Qt.callLater(() => {
                measured = true;
                aspect = implicitWidth / Math.max(1, implicitHeight);
            })
        sourceSize.height: root.height * zoom
        fillMode: root.crop ? Image.Stretch : Image.PreserveAspectCrop
        height: root.height * zoom
        width: root.crop ? height * aspect : root.width
        x: root.crop ? Math.min(0, Math.max(root.width - width, root.width / 2 - root.crop.cx * width)) : 0
        y: root.crop ? Math.min(0, Math.max(root.height - height, root.height / 2 - root.crop.cy * height)) : 0
    }
}
