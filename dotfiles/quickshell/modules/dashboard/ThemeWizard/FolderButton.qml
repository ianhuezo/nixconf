import qs.components
import QtQuick
import qs.services

IconButton {
    id: root
    iconName: "folder"
    iconSize: 24
    iconColor: Color.palette.base04
    tooltip: "Open File"

    signal opened(bool isOpen)
    signal pathAdded(string path)

    onClicked: {
        if (!fileExplorer.running) {
            root.opened(true);
            fileExplorer.running = true;
        }
    }

    ThunarOpener {
        id: fileExplorer
        onRunningChanged: if (!running) root.opened(false)
        onClosed: path => {
            console.debug(`Got path ${path}`);
            root.opened(false);
            root.pathAdded(path);
            fileExplorer.running = false;
        }
        onError: error => {
            console.debug(`${error}`);
            root.opened(false);
            fileExplorer.running = false;
        }
    }
}
