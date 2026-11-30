import Quickshell
import Quickshell.Io
import QtQuick
import qs.services

Scope {
    id: root

    readonly property string selected: ShellConf.get("mascot", "name", "none")

    IpcHandler {
        target: "mascot"

        function select(name: string): void {
            if (name !== "none")
                ShellConf.set("mascot", "last", name);
            ShellConf.set("mascot", "name", name);
        }

        function off(): void {
            ShellConf.set("mascot", "name", "none");
        }

        function toggle(): void {
            if (root.selected && root.selected !== "none")
                off();
            else
                select(ShellConf.get("mascot", "last", "rem"));
        }

        function current(): string {
            return root.selected;
        }
    }

    Variants {
        model: root.selected && root.selected !== "none" ? [root.selected] : []

        delegate: DesktopMascot {}
    }
}
