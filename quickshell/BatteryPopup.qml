import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "core"

BarPopup {
    id: root

    property var battery: null
    popupWidth: 360

    property var stats: ({
        status: "",
        bat_power_w: 0,
        energy_now_wh: 0,
        energy_full_wh: 0,
        health_pct: 0,
        cycles: 0,
        ac_online: false,
        charger_max_w: 0,
        charger_now_w: 0,
        charger_v: 0,
        charger_a: 0,
        total_cpu: 0,
        apps: []
    })

    readonly property real pctFraction: battery ? Math.max(0, Math.min(1, battery.percentage)) : 0
    readonly property int pctInt: Math.round(pctFraction * 100)
    readonly property bool isCharging: battery && (
        battery.state === UPowerDeviceState.Charging ||
        battery.state === UPowerDeviceState.PendingCharge
    )
    readonly property bool isDischarging: battery && (
        battery.state === UPowerDeviceState.Discharging ||
        battery.state === UPowerDeviceState.PendingDischarge
    )
    readonly property bool isFullyCharged: battery && battery.state === UPowerDeviceState.FullyCharged
    readonly property bool onExternalPower: Boolean(stats.ac_online) || isCharging || isFullyCharged

    readonly property real liveBatWatts: {
        if (stats.bat_power_w > 0) return stats.bat_power_w
        if (battery && battery.changeRate > 0) return battery.changeRate
        return 0
    }

    function refreshStats() {
        if (!statsProc.running) {
            statsProc.running = true
        }
    }

    onOpenChanged: {
        if (open) {
            refreshStats()
            pollTimer.restart()
        } else {
            pollTimer.restart()
        }
    }

    // Refresh every 10s while open, every 3 minutes in the background
    Timer {
        id: pollTimer
        interval: root.open ? 10000 : 180000
        running: true
        repeat: true
        onTriggered: root.refreshStats()
    }

    // Warm the baseline once shortly after shell startup
    Timer {
        interval: 3000
        running: true
        repeat: false
        onTriggered: root.refreshStats()
    }

    // Refresh shortly after plugging/unplugging power so USB-C PD wattage settles
    Timer {
        id: plugDebounce
        interval: 1500
        repeat: false
        onTriggered: root.refreshStats()
    }

    Connections {
        target: root.battery
        function onStateChanged() {
            plugDebounce.restart()
        }
    }

    Process {
        id: statsProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/core/power_stats.py"]
        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim()
                if (!raw) return
                try {
                    root.stats = JSON.parse(raw)
                } catch (e) {
                    console.warn("power_stats parse error:", e)
                }
            }
        }
    }

    function batteryGlyph() {
        if (isCharging) return "󰂄"
        if (isFullyCharged) return "󰂅"
        const icons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
        const idx = Math.min(icons.length - 1, Math.max(0, Math.floor(pctInt / 10)))
        return icons[idx]
    }

    function accentColor() {
        if (isCharging || isFullyCharged) return Theme.foam
        if (pctInt <= 15) return Theme.love
        if (pctInt <= 25) return Theme.gold
        return Theme.rose
    }

    function statusHeading() {
        if (!battery) return "BATTERY"
        switch (battery.state) {
            case UPowerDeviceState.Charging: return "CHARGING"
            case UPowerDeviceState.Discharging: return "ON BATTERY"
            case UPowerDeviceState.FullyCharged: return "FULLY CHARGED"
            case UPowerDeviceState.PendingCharge: return "PLUGGED IN"
            case UPowerDeviceState.PendingDischarge: return "ON BATTERY"
            default: return "BATTERY"
        }
    }

    function formatDuration(seconds) {
        if (!seconds || seconds <= 0) return "—"
        const totalMin = Math.round(seconds / 60)
        const h = Math.floor(totalMin / 60)
        const m = totalMin % 60
        if (h > 0 && m > 0) return h + "h " + m + "m"
        if (h > 0) return h + "h"
        return m + "m"
    }

    function timeLabel() {
        if (isCharging) return "Time to full"
        if (isDischarging) return "Time left"
        return "Status"
    }

    function timeValue() {
        if (!battery) return "—"
        if (isCharging) return formatDuration(battery.timeToFull)
        if (isDischarging) return formatDuration(battery.timeToEmpty)
        if (isFullyCharged) return "Full"
        return "Holding"
    }

    function formatWatts(w) {
        if (!w || w <= 0) return "—"
        return (w >= 10 ? w.toFixed(1) : w.toFixed(1)) + " W"
    }

    function chargerDisplay() {
        if (stats.charger_max_w > 0) {
            const rated = Math.round(stats.charger_max_w) + " W"
            if (stats.charger_v > 0 && stats.charger_a > 0) {
                return rated + " (" + Math.round(stats.charger_v) + "V)"
            }
            return rated
        }
        if (stats.charger_now_w > 0) return formatWatts(stats.charger_now_w)
        if (liveBatWatts > 0) return formatWatts(liveBatWatts)
        return "AC"
    }

    function profileIcon(val) {
        if (val === PowerProfile.PowerSaver) return "󰌪"
        if (val === PowerProfile.Performance) return "󰓅"
        return "󰊚"
    }

    ColumnLayout {
        width: parent.width
        spacing: 12

        // ---------- Hero (Omarchy-inspired): icon · title/status · large % ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: root.batteryGlyph()
                font.family: Theme.fontFamily
                font.pixelSize: 28
                color: root.accentColor()
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: "Battery"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize + 2
                    font.bold: true
                    color: Theme.text
                }

                Text {
                    text: root.statusHeading()
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1.1
                    color: root.accentColor()
                }
            }

            Text {
                text: root.pctInt + "%"
                font.family: Theme.fontFamily
                font.pixelSize: 26
                font.bold: true
                color: Theme.text
            }
        }

        // ---------- Battery progress bar (pulses subtly while charging) ----------
        Rectangle {
            id: barTrack
            Layout.fillWidth: true
            implicitHeight: 8
            radius: 4
            color: Theme.overlay

            Rectangle {
                height: parent.height
                width: Math.max(parent.height, parent.width * root.pctFraction)
                radius: parent.radius
                color: root.accentColor()

                Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }

                SequentialAnimation on opacity {
                    running: root.isCharging && !root.isFullyCharged && root.open
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { from: 1.0; to: 0.55; duration: 950; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.55; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
                }
            }
        }

        // ---------- Two-column stats grid (Omarchy InfoPair style) ----------
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            // Left column: Health & Capacity
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Capacity"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.muted
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.stats.energy_full_wh > 0 ? (root.stats.energy_full_wh.toFixed(1) + " Wh") : "—"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Health"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.muted
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: {
                            if (root.stats.health_pct <= 0) return "—"
                            return root.stats.cycles > 0
                                ? (root.stats.health_pct + "% · " + root.stats.cycles + " cyc")
                                : (root.stats.health_pct + "%")
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }
                }
            }

            // Right column: Time & Live Wattage / Charger Wattage
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: root.timeLabel()
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.muted
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.timeValue()
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: root.onExternalPower ? "Charger" : "Power draw"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.muted
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.onExternalPower ? root.chargerDisplay() : root.formatWatts(root.liveBatWatts)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: true
                        color: root.onExternalPower ? Theme.foam : Theme.gold
                    }
                }

                // When actively charging with a PD charger, also show live battery charge rate
                RowLayout {
                    visible: root.isCharging && root.stats.charger_max_w > 0 && root.liveBatWatts > 0
                    Layout.fillWidth: true
                    Text {
                        text: "Charging"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.muted
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "+" + root.formatWatts(root.liveBatWatts)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.foam
                    }
                }
            }
        }

        // ---------- Divider ----------
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.highlightMed
            opacity: 0.6
        }

        // ---------- Top 5 power-drawing apps ----------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: "TOP POWER APPS"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.bold: true
                    font.letterSpacing: 1.0
                    color: Theme.muted
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: {
                        if (root.isDischarging && root.liveBatWatts > 0) {
                            return root.formatWatts(root.liveBatWatts) + " draw"
                        }
                        if (root.stats.total_cpu > 0) {
                            return root.stats.total_cpu.toFixed(0) + "% CPU"
                        }
                        return ""
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.subtle
                }
            }

            Repeater {
                model: root.stats.apps || []

                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: modelData.name
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            text: {
                                const cpuStr = modelData.cpu.toFixed(1) + "%"
                                if (root.isDischarging && modelData.watts >= 0.05) {
                                    return "~" + modelData.watts.toFixed(1) + " W  " + cpuStr
                                }
                                return cpuStr
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: (root.isDischarging && modelData.watts >= 1.5) ? Theme.gold : Theme.subtle
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 3
                        radius: 2
                        color: Theme.overlay

                        Rectangle {
                            height: parent.height
                            width: Math.max(4, parent.width * modelData.bar)
                            radius: parent.radius
                            color: root.isDischarging ? Theme.rose : Theme.iris
                            opacity: 0.85
                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }

            Text {
                visible: !root.stats.apps || root.stats.apps.length === 0
                text: statsProc.running ? "Measuring power usage..." : "System idle"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.muted
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                Layout.bottomMargin: 2
            }
        }

        // ---------- Divider ----------
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.highlightMed
            opacity: 0.6
        }

        // ---------- Power profiles (Omarchy-style horizontal buttons) ----------
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7

            Text {
                text: "POWER PROFILE"
                font.family: Theme.fontFamily
                font.pixelSize: 10
                font.bold: true
                font.letterSpacing: 1.0
                color: Theme.muted
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: {
                        const profiles = [
                            { label: "Saver", value: PowerProfile.PowerSaver },
                            { label: "Balanced", value: PowerProfile.Balanced }
                        ]
                        if (PowerProfiles.hasPerformanceProfile) {
                            profiles.push({ label: "Perf", value: PowerProfile.Performance })
                        }
                        return profiles
                    }

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: PowerProfiles.profile === modelData.value

                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: Theme.pillRadius
                        color: active ? Theme.rose : (profMouse.containsMouse ? Theme.itemHover : Theme.surface)
                        border.width: active ? 0 : 1
                        border.color: Theme.highlightMed
                        Behavior on color { ColorAnimation { duration: 110 } }

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 5

                            Text {
                                text: root.profileIcon(modelData.value)
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize
                                color: active ? Theme.base : Theme.subtle
                            }

                            Text {
                                text: modelData.label
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: active
                                color: active ? Theme.base : Theme.text
                            }
                        }

                        MouseArea {
                            id: profMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: PowerProfiles.profile = modelData.value
                        }
                    }
                }
            }
        }
    }
}
