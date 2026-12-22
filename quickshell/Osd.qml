import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import "core"

Scope {
    id: root

    property bool visibleOsd: false
    property bool ready: false
    property string osdIcon: ""
    property string osdTitle: ""
    property string osdValue: ""
    property real osdFraction: 0
    property bool osdHasBar: true
    property color osdAccent: Theme.rose

    property real lastSinkVolume: -1
    property bool lastSinkMuted: false
    property bool lastSourceMuted: false
    property bool sourceInitialized: false
    property int kbdMaxBrightness: 2

    readonly property var audioSink: Pipewire.defaultAudioSink
    readonly property var audioSource: Pipewire.defaultAudioSource

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    readonly property var targetScreen: {
        const focused = Hyprland.focusedMonitor
        if (focused) {
            for (let i = 0; i < Quickshell.screens.length; i++) {
                if (Quickshell.screens[i].name === focused.name) {
                    return Quickshell.screens[i]
                }
            }
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }

    function showOsd(icon, title, value, fraction, hasBar, accent) {
        osdIcon = icon
        osdTitle = title
        osdValue = value
        osdFraction = Math.max(0, Math.min(1, fraction))
        osdHasBar = hasBar
        osdAccent = accent
        visibleOsd = true
        hideTimer.restart()
    }

    function showVolume(vol, muted) {
        const pct = Math.round(Math.max(0, Math.min(1.5, vol)) * 100)
        let icon = "󰕾"
        if (muted || pct <= 0) icon = "󰝟"
        else if (pct < 35) icon = "󰕿"
        else if (pct < 70) icon = "󰖀"

        showOsd(
            icon,
            muted ? "Muted" : "Volume",
            muted ? "Off" : (pct + "%"),
            muted ? 0 : Math.min(1, pct / 100),
            true,
            muted ? Theme.love : Theme.rose
        )
    }

    function showMicMute(muted) {
        showOsd(
            muted ? "󰍭" : "󰍬",
            "Microphone",
            muted ? "Muted" : "Active",
            muted ? 0 : 1,
            false,
            muted ? Theme.love : Theme.iris
        )
    }

    function showBrightness(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)))
        let icon = "󰃠"
        if (clamped < 35) icon = "󰃞"
        else if (clamped < 70) icon = "󰃟"

        showOsd(
            icon,
            "Brightness",
            clamped + "%",
            clamped / 100,
            true,
            Theme.gold
        )
    }

    function showKbdBacklight(level) {
        const maxLvl = Math.max(1, kbdMaxBrightness)
        const clamped = Math.max(0, Math.min(maxLvl, level))
        const frac = clamped / maxLvl
        let label = Math.round(frac * 100) + "%"
        if (clamped === 0) label = "Off"
        else if (maxLvl === 2 && clamped === 1) label = "Low"
        else if (maxLvl === 2 && clamped === 2) label = "High"

        showOsd(
            clamped === 0 ? "󰌐" : "󰌌",
            "Keyboard Light",
            label,
            frac,
            true,
            clamped === 0 ? Theme.muted : Theme.foam
        )
    }

    function showScreenshare(active) {
        showOsd(
            active ? "󰍹" : "󰶐",
            "Screen Share",
            active ? "Active" : "Stopped",
            active ? 1 : 0,
            false,
            active ? Theme.love : Theme.subtle
        )
    }

    function showDisplay() {
        const mons = Hyprland.monitors.values
        const names = []
        for (let i = 0; i < mons.length; i++) {
            if (mons[i] && mons[i].name) names.push(mons[i].name)
        }
        const label = names.length > 1
            ? names.join(" + ")
            : (names.length === 1 ? names[0] : "Display")
        showOsd(
            names.length > 1 ? "󰍺" : "󰍹",
            "Display",
            label,
            1,
            false,
            Theme.foam
        )
    }

    function showScreenshot() {
        showOsd(
            "󰄀",
            "Screenshot",
            "Saved & Copied",
            1,
            false,
            Theme.foam
        )
    }

    // Avoid firing OSD on initial shell startup/reload
    Timer {
        interval: 600
        running: true
        repeat: false
        onTriggered: {
            if (root.audioSink && root.audioSink.audio) {
                root.lastSinkVolume = root.audioSink.audio.volume
                root.lastSinkMuted = root.audioSink.audio.muted
            }
            if (root.audioSource && root.audioSource.audio) {
                root.lastSourceMuted = root.audioSource.audio.muted
                root.sourceInitialized = true
            }
            root.ready = true
        }
    }

    Timer {
        id: hideTimer
        interval: 1600
        repeat: false
        onTriggered: root.visibleOsd = false
    }

    // Volume & output mute (reactive via PipeWire)
    Connections {
        target: root.audioSink ? root.audioSink.audio : null
        function onVolumeChanged() {
            if (!root.ready || !root.audioSink || !root.audioSink.audio) return
            const v = root.audioSink.audio.volume
            if (Math.abs(v - root.lastSinkVolume) < 0.004) return
            root.lastSinkVolume = v
            root.showVolume(v, root.audioSink.audio.muted)
        }
        function onMutedChanged() {
            if (!root.ready || !root.audioSink || !root.audioSink.audio) return
            const m = root.audioSink.audio.muted
            if (m === root.lastSinkMuted) return
            root.lastSinkMuted = m
            root.showVolume(root.audioSink.audio.volume, m)
        }
    }

    // Microphone mute (reactive via PipeWire)
    Connections {
        target: root.audioSource ? root.audioSource.audio : null
        function onMutedChanged() {
            if (!root.ready || !root.audioSource || !root.audioSource.audio) return
            const m = root.audioSource.audio.muted
            if (!root.sourceInitialized) {
                root.lastSourceMuted = m
                root.sourceInitialized = true
                return
            }
            if (m === root.lastSourceMuted) return
            root.lastSourceMuted = m
            root.showMicMute(m)
        }
    }

    // Screenshare start/stop (reactive via Hyprland screencast IPC event)
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!root.ready || !event) return
            if (event.name === "screencast") {
                const state = String(event.data || "").split(",")[0]
                root.showScreenshare(state === "1")
            }
        }
    }

    // Read ThinkPad keyboard backlight max level once
    FileView {
        path: "/sys/class/leds/tpacpi::kbd_backlight/max_brightness"
        watchChanges: false
        printErrors: false
        onLoaded: {
            const parsed = parseInt(text().trim(), 10)
            if (parsed > 0) root.kbdMaxBrightness = parsed
        }
    }

    // Event-driven ThinkPad Fn+Space / keyboard backlight monitor (0% idle CPU)
    Process {
        id: kbdMonitor
        command: [
            "setpriv", "--pdeathsig=TERM",
            "gdbus", "monitor", "--system",
            "--dest", "org.freedesktop.UPower",
            "--object-path", "/org/freedesktop/UPower/KbdBacklight"
        ]
        running: true

        stdout: SplitParser {
            onRead: (line) => {
                if (!root.ready) return
                const match = /BrightnessChanged\s*\((\d+),?\)/.exec(line)
                if (match) {
                    root.showKbdBacklight(parseInt(match[1], 10))
                }
            }
        }

        onExited: kbdRestartTimer.start()
    }

    Timer {
        id: kbdRestartTimer
        interval: 5000
        repeat: false
        onTriggered: kbdMonitor.running = true
    }

    // IPC endpoints for brightness / display / manual OSD triggers
    IpcHandler {
        target: "osd"

        function brightness(pct: string): void {
            const num = parseFloat(pct)
            if (!isNaN(num)) {
                root.showBrightness(num)
            }
        }

        function kbd(level: string): void {
            const num = parseInt(level, 10)
            if (!isNaN(num)) {
                root.showKbdBacklight(num)
            }
        }

        function screenshare(state: string): void {
            root.showScreenshare(state === "on" || state === "1" || state === "true")
        }

        function display(): void {
            root.showDisplay()
        }

        function screenshot(): void {
            root.showScreenshot()
        }
    }

    PanelWindow {
        id: osdWin

        visible: root.visibleOsd || card.opacity > 0.01
        screen: root.targetScreen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        anchors {
            bottom: true
        }

        margins {
            bottom: 64
        }

        implicitWidth: 256
        implicitHeight: 56

        WlrLayershell.namespace: "quickshell-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: card
            anchors.fill: parent
            radius: Theme.radius
            color: Theme.popupBg
            border.width: 1
            border.color: root.osdAccent
            opacity: root.visibleOsd ? 1.0 : 0.0

            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 120 } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 14

                Text {
                    text: root.osdIcon
                    font.family: Theme.fontFamily
                    font.pixelSize: 22
                    color: root.osdAccent
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: root.osdTitle
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            color: Theme.text
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: root.osdValue
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                            color: root.osdAccent
                        }
                    }

                    Rectangle {
                        visible: root.osdHasBar
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        color: Theme.overlay

                        Rectangle {
                            height: parent.height
                            width: Math.max(root.osdFraction > 0 ? parent.height : 0, parent.width * root.osdFraction)
                            radius: parent.radius
                            color: root.osdAccent
                            Behavior on width { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }
    }
}
