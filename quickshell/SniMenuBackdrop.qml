import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    property string activeAddress: ""
    property int popupX: 0
    property int popupY: 0
    property int popupW: 0
    property int popupH: 0
    property double openedAt: 0

    function normalizeAddr(addr) {
        return String(addr || "").trim().toLowerCase().replace(/^0x/, "").replace(/^0+/, "")
    }

    function openMenu(itemId, itemTitle, screenName, localX, localY, globalX, globalY) {
        if (root.activeAddress.length > 0) {
            root.dismiss()
        }
        helperProc.running = false
        helperProc.command = [
            "python3",
            Quickshell.env("HOME") + "/.config/quickshell/core/sni_context_menu.py",
            String(itemId || ""),
            String(itemTitle || ""),
            String(screenName || ""),
            String(Math.round(localX)),
            String(Math.round(localY)),
            String(Math.round(globalX)),
            String(Math.round(globalY)),
        ]
        helperProc.running = true
    }

    function dismiss() {
        const addr = root.activeAddress
        root.activeAddress = ""
        if (addr.length > 0) {
            if (Hyprland.usingLua) {
                Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + addr + '" })')
            } else {
                Hyprland.dispatch("closewindow address:" + addr)
            }
        }
    }

    IpcHandler {
        target: "sniMenu"

        function open(itemId: string, itemTitle: string, screenName: string, lx: int, ly: int, gx: int, gy: int): void {
            root.openMenu(itemId, itemTitle, screenName, lx, ly, gx, gy)
        }

        function dismiss(): void {
            root.dismiss()
        }

        function state(): string {
            return JSON.stringify({
                address: root.activeAddress,
                x: root.popupX,
                y: root.popupY,
                w: root.popupW,
                h: root.popupH
            })
        }
    }

    Process {
        id: helperProc
        running: false

        stdout: SplitParser {
            onRead: (line) => {
                const trimmed = String(line || "").trim()
                if (!trimmed) return
                try {
                    const info = JSON.parse(trimmed)
                    if (info && info.address && info.w > 0 && info.h > 0) {
                        root.popupX = Math.round(info.x)
                        root.popupY = Math.round(info.y)
                        root.popupW = Math.round(info.w)
                        root.popupH = Math.round(info.h)
                        root.openedAt = Date.now()
                        root.activeAddress = String(info.address)
                    }
                } catch (e) {
                }
            }
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (!event || root.activeAddress.length === 0) return

            if (event.name === "closewindow") {
                if (root.normalizeAddr(event.data) === root.normalizeAddr(root.activeAddress)) {
                    root.activeAddress = ""
                }
            } else if (event.name === "workspace" || event.name === "workspacev2") {
                root.dismiss()
            } else if (event.name === "activewindowv2") {
                if (Date.now() - root.openedAt < 300) return
                const focused = root.normalizeAddr(event.data)
                if (focused.length > 0 && focused !== root.normalizeAddr(root.activeAddress)) {
                    root.dismiss()
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: backdropWin

            required property ShellScreen modelData
            screen: modelData
            visible: root.activeAddress.length > 0
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.namespace: "quickshell-sni-backdrop"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            readonly property var hyprMon: Hyprland.monitorFor(backdropWin.screen)
            readonly property int monX: hyprMon ? Math.round(hyprMon.x) : 0
            readonly property int monY: hyprMon ? Math.round(hyprMon.y) : 0
            readonly property int localX: root.popupX - monX
            readonly property int localY: root.popupY - monY
            readonly property bool hasHole: root.popupW > 0 && root.popupH > 0
                && localX < backdropWin.width && localY < backdropWin.height
                && (localX + root.popupW) > 0 && (localY + root.popupH) > 0

            readonly property int holeX: hasHole ? Math.max(0, localX) : 0
            readonly property int holeY: hasHole ? Math.max(0, localY) : 0
            readonly property int holeW: hasHole
                ? Math.max(0, Math.min(backdropWin.width, localX + root.popupW) - holeX)
                : 0
            readonly property int holeH: hasHole
                ? Math.max(0, Math.min(backdropWin.height, localY + root.popupH) - holeY)
                : 0

            mask: Region {
                x: 0
                y: 0
                width: backdropWin.width
                height: backdropWin.height

                Region {
                    intersection: Intersection.Subtract
                    x: backdropWin.holeX
                    y: backdropWin.holeY
                    width: backdropWin.holeW
                    height: backdropWin.holeH
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressed: root.dismiss()
            }
        }
    }
}
