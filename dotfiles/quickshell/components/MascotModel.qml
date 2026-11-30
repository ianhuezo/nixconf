import QtQuick
import Mascot3D

GltfMascot {
    property Item host

    source: host?.source ?? ""
    settings: host?.definition ?? ({})
    playing: host?.active ?? false
}
