import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking
import "core"

BarPopup {
    id: root

    property var wifiDevice: null
    property var wiredDevice: null
    property var passwordTarget: null
    property var connectingNetwork: null
    property string errorText: ""

    popupWidth: 320

    onOpenChanged: {
        if (wifiDevice) {
            wifiDevice.scannerEnabled = open
        }
        if (!open) {
            passwordTarget = null
            connectingNetwork = null
            errorText = ""
            pskInput.text = ""
        }
    }

    Connections {
        target: root.connectingNetwork
        function onConnectionFailed(reason) {
            if (reason === ConnectionFailReason.NoSecrets) {
                root.errorText = "Authentication failed — check password"
            } else {
                const label = (typeof ConnectionFailReason !== "undefined" && ConnectionFailReason.toString)
                    ? ConnectionFailReason.toString(reason)
                    : String(reason)
                root.errorText = "Connection failed (" + label + ")"
            }
            root.connectingNetwork = null
        }
        function onConnectedChanged() {
            if (root.connectingNetwork && root.connectingNetwork.connected) {
                root.errorText = ""
                root.connectingNetwork = null
            }
        }
    }

    readonly property var sortedNetworks: {
        if (!wifiDevice || !wifiDevice.networks) return []
        const raw = wifiDevice.networks.values
        const seen = {}
        const list = []
        for (let i = 0; i < raw.length; i++) {
            const n = raw[i]
            if (!n || !n.name || n.name.length === 0) continue
            const existing = seen[n.name]
            if (!existing || n.connected || (!existing.connected && n.signalStrength > existing.signalStrength)) {
                seen[n.name] = n
            }
        }
        for (const k in seen) list.push(seen[k])
        list.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.known !== b.known) return a.known ? -1 : 1
            return b.signalStrength - a.signalStrength
        })
        return list
    }

    function signalIcon(strength) {
        if (strength >= 0.75) return "󰤨"
        if (strength >= 0.50) return "󰤥"
        if (strength >= 0.25) return "󰤢"
        return "󰤟"
    }

    function isOpenSecurity(sec) {
        return sec === WifiSecurityType.Open || sec === WifiSecurityType.Owe
    }

    function isPskSecurity(sec) {
        return sec === WifiSecurityType.WpaPsk ||
               sec === WifiSecurityType.Wpa2Psk ||
               sec === WifiSecurityType.Sae
    }

    function handleNetworkClick(net) {
        errorText = ""
        if (net.connected) {
            net.disconnect()
            return
        }
        if (net.known || isOpenSecurity(net.security)) {
            passwordTarget = null
            connectingNetwork = net
            net.connect()
        } else if (isPskSecurity(net.security)) {
            passwordTarget = net
            pskInput.text = ""
            pskInput.forceActiveFocus()
        } else {
            passwordTarget = null
            errorText = "Enterprise Wi-Fi — configure via settings (󰒓)"
        }
    }

    function submitPassword() {
        if (!passwordTarget || pskInput.text.length === 0) return
        const target = passwordTarget
        const psk = pskInput.text
        passwordTarget = null
        pskInput.text = ""
        connectingNetwork = target
        target.connectWithPsk(psk)
    }

    ColumnLayout {
        width: parent.width
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true

            Text {
                text: "Wi-Fi"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                color: Theme.text
            }

            Item { Layout.fillWidth: true }

            // Open nm-connection-editor
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.pillRadius
                color: nmEditMouse.containsMouse ? Theme.itemHover : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰒓"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: Theme.subtle
                }

                MouseArea {
                    id: nmEditMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Quickshell.execDetached(["nm-connection-editor"])
                        root.requestClose()
                    }
                }
            }

            // Wi-Fi toggle switch
            Rectangle {
                implicitWidth: 40
                implicitHeight: 22
                radius: 11
                color: Networking.wifiEnabled ? Theme.foam : Theme.overlay
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle {
                    width: 16
                    height: 16
                    radius: 8
                    y: 3
                    x: Networking.wifiEnabled ? parent.width - width - 3 : 3
                    color: Theme.base
                    Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                }
            }
        }

        // Wired connection banner
        Rectangle {
            visible: Boolean(root.wiredDevice && root.wiredDevice.connected)
            Layout.fillWidth: true
            implicitHeight: 34
            radius: Theme.pillRadius
            color: Theme.surface

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                Text {
                    text: "󰈀"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: Theme.foam
                }

                Text {
                    text: root.wiredDevice ? ("Ethernet (" + root.wiredDevice.name + ")") : "Ethernet"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.text
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: "Connected"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.foam
                }
            }
        }

        // Inline password box for unknown secured Wi-Fi
        Rectangle {
            visible: root.passwordTarget !== null
            Layout.fillWidth: true
            implicitHeight: pskCol.implicitHeight + 16
            radius: Theme.pillRadius
            color: Theme.surface
            border.width: 1
            border.color: Theme.rose

            ColumnLayout {
                id: pskCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                Text {
                    text: root.passwordTarget ? ("Password for " + root.passwordTarget.name) : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.rose
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 6
                        color: Theme.base
                        border.width: 1
                        border.color: Theme.highlightMed

                        TextInput {
                            id: pskInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            color: Theme.text
                            selectionColor: Theme.highlightMed
                            selectedTextColor: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            clip: true
                            onAccepted: root.submitPassword()
                            Keys.onEscapePressed: root.passwordTarget = null
                        }
                    }

                    Rectangle {
                        implicitWidth: 64
                        implicitHeight: 30
                        radius: 6
                        color: Theme.rose

                        Text {
                            anchors.centerIn: parent
                            text: "Join"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                            color: Theme.base
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.submitPassword()
                        }
                    }
                }
            }
        }

        // Network list
        ListView {
            Layout.fillWidth: true
            implicitHeight: Math.min(260, Math.max(0, count * 40 - 4))
            visible: Networking.wifiEnabled && root.sortedNetworks.length > 0
            clip: true
            spacing: 4
            model: root.sortedNetworks

            delegate: Rectangle {
                id: netRow
                required property var modelData
                width: ListView.view.width
                implicitHeight: 36
                radius: Theme.pillRadius
                color: modelData.connected ? Theme.surface : (netMouse.containsMouse ? Theme.itemHover : "transparent")
                border.width: modelData.connected ? 1 : 0
                border.color: Theme.foam

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Text {
                        text: root.signalIcon(modelData.signalStrength)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: modelData.connected ? Theme.foam : Theme.subtle
                    }

                    Text {
                        text: modelData.name
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: modelData.connected
                        color: modelData.connected ? Theme.text : Theme.subtle
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        visible: !root.isOpenSecurity(modelData.security)
                        text: "󰌾"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.muted
                    }

                    Text {
                        text: {
                            if (modelData.stateChanging) return "..."
                            if (modelData.connected) return "Connected"
                            return Math.round(modelData.signalStrength * 100) + "%"
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: modelData.connected ? Theme.foam : Theme.muted
                    }
                }

                MouseArea {
                    id: netMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.handleNetworkClick(modelData)
                }
            }
        }

        // Empty / disabled states
        Text {
            visible: !Networking.wifiEnabled || root.sortedNetworks.length === 0
            text: !Networking.wifiEnabled ? "Wi-Fi is turned off" : "Scanning for networks..."
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.muted
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 8
            Layout.bottomMargin: 8
        }

        Text {
            visible: root.errorText.length > 0
            text: root.errorText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.love
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}
