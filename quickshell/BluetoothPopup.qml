import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import "core"

BarPopup {
    id: root

    popupWidth: 310

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool blocked: Boolean(adapter && adapter.state === BluetoothAdapterState.Blocked)

    onOpenChanged: {
        if (!open && adapter && adapter.discovering) {
            adapter.discovering = false
        }
    }

    readonly property var sortedDevices: {
        const raw = Bluetooth.devices.values
        const list = []
        for (let i = 0; i < raw.length; i++) {
            const d = raw[i]
            if (!d) continue
            if (!d.paired && !d.connected && (!d.name || d.name === d.address)) continue
            list.push(d)
        }
        list.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.paired !== b.paired) return a.paired ? -1 : 1
            return (a.name || a.address).localeCompare(b.name || b.address)
        })
        return list
    }

    ColumnLayout {
        width: parent.width
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true

            Text {
                text: "Bluetooth"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                color: Theme.text
            }

            Item { Layout.fillWidth: true }

            // Scan button
            Rectangle {
                visible: Boolean(root.adapter && root.adapter.enabled)
                implicitWidth: scanLabel.implicitWidth + 14
                implicitHeight: 24
                radius: Theme.pillRadius
                color: (root.adapter && root.adapter.discovering) ? Theme.iris : (scanMouse.containsMouse ? Theme.itemHover : Theme.surface)

                Text {
                    id: scanLabel
                    anchors.centerIn: parent
                    text: (root.adapter && root.adapter.discovering) ? "Scanning..." : "Scan"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: (root.adapter && root.adapter.discovering) ? Theme.base : Theme.subtle
                }

                MouseArea {
                    id: scanMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.adapter) root.adapter.discovering = !root.adapter.discovering
                    }
                }
            }

            // Power switch
            Rectangle {
                visible: Boolean(root.adapter)
                implicitWidth: 40
                implicitHeight: 22
                radius: 11
                color: (root.adapter && root.adapter.enabled) ? Theme.iris : Theme.overlay
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle {
                    width: 16
                    height: 16
                    radius: 8
                    y: 3
                    x: (root.adapter && root.adapter.enabled) ? parent.width - width - 3 : 3
                    color: Theme.base
                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!root.adapter) return
                        if (root.blocked) {
                            Quickshell.execDetached(["rfkill", "unblock", "bluetooth"])
                        } else {
                            root.adapter.enabled = !root.adapter.enabled
                        }
                    }
                }
            }
        }

        // Device list
        ListView {
            Layout.fillWidth: true
            implicitHeight: Math.min(260, Math.max(0, count * 42 - 4))
            visible: Boolean(root.adapter && root.adapter.enabled && root.sortedDevices.length > 0)
            clip: true
            spacing: 4
            model: root.sortedDevices

            delegate: Rectangle {
                required property var modelData
                readonly property bool busy: modelData.state === BluetoothDeviceState.Connecting ||
                                             modelData.state === BluetoothDeviceState.Disconnecting ||
                                             modelData.pairing

                width: ListView.view.width
                implicitHeight: 38
                radius: Theme.pillRadius
                color: modelData.connected ? Theme.surface : (devMouse.containsMouse ? Theme.itemHover : "transparent")
                border.width: modelData.connected ? 1 : 0
                border.color: Theme.iris

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Text {
                        text: modelData.connected ? "󰂱" : "󰂯"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: modelData.connected ? Theme.iris : Theme.muted
                    }

                    Text {
                        text: modelData.name || modelData.deviceName || modelData.address
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: modelData.connected
                        color: modelData.connected ? Theme.text : Theme.subtle
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: modelData.connected && modelData.batteryAvailable
                        text: Math.round(modelData.battery * 100) + "%"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.foam
                    }

                    Text {
                        text: {
                            if (busy) return "..."
                            if (modelData.connected) return "Connected"
                            if (modelData.paired) return "Connect"
                            return "Pair"
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: busy ? Theme.gold : (modelData.connected ? Theme.iris : Theme.muted)
                    }
                }

                MouseArea {
                    id: devMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (modelData.connected) {
                            modelData.disconnect()
                        } else if (modelData.paired) {
                            modelData.connect()
                        } else {
                            modelData.pair()
                        }
                    }
                }
            }
        }

        Text {
            visible: !root.adapter || !root.adapter.enabled || root.sortedDevices.length === 0
            text: {
                if (!root.adapter) return "No Bluetooth adapter found"
                if (root.blocked) return "Bluetooth is blocked by rfkill — click the switch to unblock"
                if (!root.adapter.enabled) return "Bluetooth is turned off"
                return "No devices found — click Scan"
            }
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.muted
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 8
            Layout.bottomMargin: 8
        }
    }
}
