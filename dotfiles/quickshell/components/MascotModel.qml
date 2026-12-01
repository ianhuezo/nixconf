import QtQuick
import Mascot3D

GltfMascot {
    property Item host

    source: host?.source ?? ""
    settings: Object.assign({ directory: decodeURIComponent((host?.directory ?? "").replace(/^file:\/\//, "")) }, host?.definition ?? {})
    playing: host?.active ?? false
}
