import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Widgets
import "core"

PanelWindow {
    id: bar

    anchors {
        top: true
        left: true
        right: true
    }

    implicitHeight: Theme.barHeight
    color: Theme.barBg

    WlrLayershell.namespace: "quickshell-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    property string activePopup: ""
    property var trayMenuHandle: null
    property Item trayMenuAnchorItem: null
    property string trayMenuTitle: ""
    property bool launcherOpen: false
    property var sniBackdrop: null
    onLauncherOpenChanged: {
        if (launcherOpen) activePopup = ""
    }

    readonly property var hyprMonitor: Hyprland.monitorFor(screen)

    // Track default PipeWire sink and source so volume/muted stay live
    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    readonly property var wifiDevice: {
        const devs = Networking.devices.values
        for (let i = 0; i < devs.length; i++) {
            if (devs[i] && devs[i].type === DeviceType.Wifi) return devs[i]
        }
        return null
    }

    readonly property var wiredDevice: {
        const devs = Networking.devices.values
        for (let i = 0; i < devs.length; i++) {
            if (devs[i] && devs[i].type === DeviceType.Wired) return devs[i]
        }
        return null
    }

    readonly property var activeWifiNetwork: {
        if (!wifiDevice || !wifiDevice.networks) return null
        const nets = wifiDevice.networks.values
        for (let i = 0; i < nets.length; i++) {
            if (nets[i] && nets[i].connected) return nets[i]
        }
        return null
    }

    readonly property bool btEnabled: Bluetooth.defaultAdapter ? Bluetooth.defaultAdapter.enabled : false
    readonly property int btConnectedCount: {
        const devs = Bluetooth.devices.values
        let count = 0
        for (let i = 0; i < devs.length; i++) {
            if (devs[i] && devs[i].connected) count++
        }
        return count
    }

    readonly property var audioSink: Pipewire.defaultAudioSink
    readonly property bool audioMuted: audioSink && audioSink.audio ? audioSink.audio.muted : false
    readonly property int audioVolume: audioSink && audioSink.audio ? Math.round(audioSink.audio.volume * 100) : 0

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery && battery.ready && battery.isLaptopBattery
    readonly property int batteryPct: hasBattery ? Math.round(battery.percentage * 100) : 0
    readonly property bool batteryCharging: hasBattery && (
        battery.state === UPowerDeviceState.Charging ||
        battery.state === UPowerDeviceState.PendingCharge
    )

    function togglePopup(name) {
        activePopup = (activePopup === name) ? "" : name
    }

    function wifiIcon() {
        if (wiredDevice && wiredDevice.connected && !activeWifiNetwork) return "󰈀"
        if (!Networking.wifiEnabled || !activeWifiNetwork) return "󰖪"
        const s = activeWifiNetwork.signalStrength
        if (s >= 0.75) return "󰤨"
        if (s >= 0.50) return "󰤥"
        if (s >= 0.25) return "󰤢"
        return "󰤟"
    }

    function volumeIcon() {
        if (audioMuted || audioVolume <= 0) return "󰝟"
        if (audioVolume < 35) return "󰕿"
        if (audioVolume < 70) return "󰖀"
        return "󰕾"
    }

    function batteryIcon() {
        if (batteryCharging) return "󰂄"
        const icons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
        const idx = Math.min(icons.length - 1, Math.max(0, Math.floor(batteryPct / 10)))
        return icons[idx]
    }

    function batteryColor() {
        if (!battery) return Theme.text
        if (batteryCharging || battery.state === UPowerDeviceState.FullyCharged) return Theme.foam
        if (batteryPct <= 15) return Theme.love
        if (batteryPct <= 25) return Theme.gold
        return Theme.text
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12

        // Left: dynamic workspaces
        Workspaces {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            monitor: bar.hyprMonitor
        }

        // Center: clickable clock -> calendar popup
        Rectangle {
            id: clockBtn
            anchors.centerIn: parent
            implicitHeight: 22
            implicitWidth: clockText.implicitWidth + 16
            radius: Theme.pillRadius
            color: bar.activePopup === "calendar" ? Theme.barActive : (clockMouse.containsMouse ? Theme.barHover : "transparent")
            Behavior on color { ColorAnimation { duration: 110 } }

            Text {
                id: clockText
                anchors.centerIn: parent
                text: Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                color: Theme.text
                style: Text.Outline
                styleColor: Qt.alpha(Theme.base, 0.75)
            }

            MouseArea {
                id: clockMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bar.togglePopup("calendar")
            }
        }

        // Right: System Tray, Wi-Fi, Bluetooth, Volume, Battery
        RowLayout {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            // System tray icons
            RowLayout {
                id: trayRow
                visible: SystemTray.items.values.length > 0
                spacing: 2

                Repeater {
                    model: SystemTray.items

                    delegate: Rectangle {
                        id: trayBtn
                        required property SystemTrayItem modelData

                        implicitHeight: 22
                        implicitWidth: 24
                        radius: Theme.pillRadius
                        color: (bar.activePopup === "tray" && bar.trayMenuHandle === modelData.menu)
                            ? Theme.barActive
                            : (trayMouse.containsMouse ? Theme.barHover : "transparent")
                        Behavior on color { ColorAnimation { duration: 110 } }

                        IconImage {
                            anchors.centerIn: parent
                            implicitSize: 16
                            mipmap: true
                            source: modelData.icon
                        }

                        MouseArea {
                            id: trayMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && modelData.onlyMenu)) {
                                    if (modelData.hasMenu && modelData.menu) {
                                        if (bar.activePopup === "tray" && bar.trayMenuHandle === modelData.menu) {
                                            bar.activePopup = ""
                                        } else {
                                            bar.trayMenuHandle = modelData.menu
                                            bar.trayMenuAnchorItem = trayBtn
                                            bar.trayMenuTitle = modelData.tooltipTitle || modelData.title || ""
                                            bar.activePopup = "tray"
                                        }
                                    } else {
                                        bar.activePopup = ""
                                        const pt = trayBtn.mapToItem(null, mouse.x, mouse.y)
                                        const monX = bar.hyprMonitor ? bar.hyprMonitor.x : 0
                                        const monY = bar.hyprMonitor ? bar.hyprMonitor.y : 0
                                        if (bar.sniBackdrop) {
                                            bar.sniBackdrop.openMenu(
                                                modelData.id || "",
                                                modelData.title || "",
                                                bar.screen ? bar.screen.name : "",
                                                pt.x,
                                                bar.height,
                                                monX + pt.x,
                                                monY + bar.height
                                            )
                                        }
                                    }
                                } else if (mouse.button === Qt.MiddleButton) {
                                    bar.activePopup = ""
                                    modelData.secondaryActivate()
                                } else {
                                    bar.activePopup = ""
                                    modelData.activate()
                                }
                            }
                            onWheel: (wheel) => {
                                modelData.scroll(wheel.angleDelta.y, false)
                            }
                        }
                    }
                }
            }

            // Subtle divider between tray and status icons
            Rectangle {
                visible: SystemTray.items.values.length > 0
                implicitWidth: 1
                implicitHeight: 12
                color: Theme.highlightMed
                Layout.leftMargin: 2
                Layout.rightMargin: 2
            }

            // Wi-Fi
            Rectangle {
                id: wifiBtn
                implicitHeight: 22
                implicitWidth: wifiRow.implicitWidth + 14
                radius: Theme.pillRadius
                color: bar.activePopup === "wifi" ? Theme.barActive : (wifiMouse.containsMouse ? Theme.barHover : "transparent")
                Behavior on color { ColorAnimation { duration: 110 } }

                RowLayout {
                    id: wifiRow
                    anchors.centerIn: parent
                    spacing: 5

                    Text {
                        text: bar.wifiIcon()
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: (bar.activeWifiNetwork || (bar.wiredDevice && bar.wiredDevice.connected)) ? Theme.foam : Theme.muted
                    }
                }

                MouseArea {
                    id: wifiMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.togglePopup("wifi")
                }
            }

            // Bluetooth
            Rectangle {
                id: btBtn
                implicitHeight: 22
                implicitWidth: btRow.implicitWidth + 14
                radius: Theme.pillRadius
                color: bar.activePopup === "bluetooth" ? Theme.barActive : (btMouse.containsMouse ? Theme.barHover : "transparent")
                Behavior on color { ColorAnimation { duration: 110 } }

                RowLayout {
                    id: btRow
                    anchors.centerIn: parent
                    spacing: 4

                    Text {
                        text: !bar.btEnabled ? "󰂲" : (bar.btConnectedCount > 0 ? "󰂱" : "󰂯")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: !bar.btEnabled ? Theme.muted : (bar.btConnectedCount > 0 ? Theme.iris : Theme.text)
                    }
                }

                MouseArea {
                    id: btMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.togglePopup("bluetooth")
                }
            }

            // Volume
            Rectangle {
                id: volBtn
                implicitHeight: 22
                implicitWidth: volRow.implicitWidth + 14
                radius: Theme.pillRadius
                color: bar.activePopup === "volume" ? Theme.barActive : (volMouse.containsMouse ? Theme.barHover : "transparent")
                Behavior on color { ColorAnimation { duration: 110 } }

                RowLayout {
                    id: volRow
                    anchors.centerIn: parent
                    spacing: 5

                    Text {
                        text: bar.volumeIcon()
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: bar.audioMuted ? Theme.love : Theme.rose
                    }

                    Text {
                        text: bar.audioMuted ? "mute" : (bar.audioVolume + "%")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: bar.audioMuted ? Theme.muted : Theme.text
                    }
                }

                MouseArea {
                    id: volMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: (mouse) => {
                        if (mouse.button === Qt.MiddleButton) {
                            if (bar.audioSink && bar.audioSink.audio) {
                                bar.audioSink.audio.muted = !bar.audioSink.audio.muted
                            }
                        } else {
                            bar.togglePopup("volume")
                        }
                    }
                    onWheel: (wheel) => {
                        if (!bar.audioSink || !bar.audioSink.audio) return
                        const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                        const next = Math.max(0.0, Math.min(1.0, bar.audioSink.audio.volume + step))
                        bar.audioSink.audio.volume = next
                    }
                }
            }

            // Battery
            Rectangle {
                id: batBtn
                visible: bar.hasBattery
                implicitHeight: 22
                implicitWidth: batRow.implicitWidth + 14
                radius: Theme.pillRadius
                color: bar.activePopup === "battery" ? Theme.barActive : (batMouse.containsMouse ? Theme.barHover : "transparent")
                Behavior on color { ColorAnimation { duration: 110 } }

                RowLayout {
                    id: batRow
                    anchors.centerIn: parent
                    spacing: 5

                    Text {
                        text: bar.batteryIcon()
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.iconSize
                        color: bar.batteryColor()
                    }

                    Text {
                        text: bar.batteryPct + "%"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: bar.batteryColor()
                    }
                }

                MouseArea {
                    id: batMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.togglePopup("battery")
                }
            }
        }
    }

    // Popups
    TrayMenuPopup {
        barWindow: bar
        anchorItem: bar.trayMenuAnchorItem || trayRow
        open: bar.activePopup === "tray"
        rootMenu: bar.trayMenuHandle
        menuTitle: bar.trayMenuTitle
        onRequestClose: bar.activePopup = ""
    }

    CalendarPopup {
        barWindow: bar
        anchorItem: clockBtn
        open: bar.activePopup === "calendar"
        today: clock.date
        onRequestClose: bar.activePopup = ""
    }

    WifiPopup {
        barWindow: bar
        anchorItem: wifiBtn
        open: bar.activePopup === "wifi"
        wifiDevice: bar.wifiDevice
        wiredDevice: bar.wiredDevice
        onRequestClose: bar.activePopup = ""
    }

    BluetoothPopup {
        barWindow: bar
        anchorItem: btBtn
        open: bar.activePopup === "bluetooth"
        onRequestClose: bar.activePopup = ""
    }

    VolumePopup {
        barWindow: bar
        anchorItem: volBtn
        open: bar.activePopup === "volume"
        onRequestClose: bar.activePopup = ""
    }

    BatteryPopup {
        barWindow: bar
        anchorItem: batBtn
        open: bar.activePopup === "battery"
        battery: bar.battery
        onRequestClose: bar.activePopup = ""
    }
}
