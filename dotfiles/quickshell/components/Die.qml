import QtQuick

Item {
    id: root
    property real size: 26
    property int value: 1
    property color body: "white"
    property color pip: "black"
    property color accent: "red"
    readonly property var sides: [1, 2, 3, 4, 5, 6].filter(n => n !== value && n !== 7 - value)
    readonly property var layouts: ({
            1: [[50, 50]],
            2: [[27, 27], [73, 73]],
            3: [[27, 27], [50, 50], [73, 73]],
            4: [[27, 27], [73, 27], [27, 73], [73, 73]],
            5: [[27, 27], [73, 27], [50, 50], [27, 73], [73, 73]],
            6: [[27, 25], [73, 25], [27, 50], [73, 50], [27, 75], [73, 75]]
        })
    width: size
    height: size

    component Face: Rectangle {
        id: face
        property int pips
        property point origin
        property point across
        property point down
        width: 100
        height: 100
        radius: 22
        antialiasing: true
        border.width: 4
        border.color: Qt.darker(root.body, 1.5)
        transform: Matrix4x4 {
            matrix: Qt.matrix4x4(across.x / 100, down.x / 100, 0, origin.x, across.y / 100, down.y / 100, 0, origin.y, 0, 0, 1, 0, 0, 0, 0, 1)
        }

        Repeater {
            model: root.layouts[face.pips]

            Rectangle {
                required property var modelData
                x: modelData[0] - 9
                y: modelData[1] - 9
                width: 18
                height: 18
                radius: 9
                antialiasing: true
                color: face.pips === 1 ? root.accent : root.pip
            }
        }
    }

    Face {
        pips: root.value
        color: root.body
        origin: Qt.point(0, root.size / 4)
        across: Qt.point(root.size / 2, -root.size / 4)
        down: Qt.point(root.size / 2, root.size / 4)
    }

    Face {
        pips: root.sides[0]
        color: Qt.darker(root.body, 1.15)
        origin: Qt.point(0, root.size / 4)
        across: Qt.point(root.size / 2, root.size / 4)
        down: Qt.point(0, root.size / 2)
    }

    Face {
        pips: root.sides.find(n => n !== root.sides[0] && n !== 7 - root.sides[0])
        color: Qt.darker(root.body, 1.35)
        origin: Qt.point(root.size / 2, root.size / 2)
        across: Qt.point(root.size / 2, -root.size / 4)
        down: Qt.point(0, root.size / 2)
    }
}
