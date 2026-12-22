import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import "core"

BarPopup {
    id: root

    popupWidth: 310

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource

    readonly property var audioSinks: {
        const nodes = Pipewire.nodes.values
        const list = []
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i]
            if (n && n.isSink && !n.isStream && n.audio) list.push(n)
        }
        return list
    }

    readonly property var audioSources: {
        const nodes = Pipewire.nodes.values
        const list = []
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i]
            if (n && !n.isSink && !n.isStream && n.audio) list.push(n)
        }
        return list
    }

    PwObjectTracker {
        objects: root.open ? root.audioSinks.concat(root.audioSources) : []
    }

    ColumnLayout {
        width: parent.width
        spacing: 12

        // Output volume header
        RowLayout {
            Layout.fillWidth: true

            Text {
                text: "Volume"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                color: Theme.text
            }

            Item { Layout.fillWidth: true }

            Text {
                text: (root.sink && root.sink.audio)
                    ? (root.sink.audio.muted ? "Muted" : Math.round(root.sink.audio.volume * 100) + "%")
                    : "—"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: (root.sink && root.sink.audio && root.sink.audio.muted) ? Theme.love : Theme.rose
            }
        }

        // Output slider
        RowLayout {
            visible: Boolean(root.sink && root.sink.audio)
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                radius: Theme.pillRadius
                color: outMuteMouse.containsMouse ? Theme.itemHover : Theme.surface

                Text {
                    anchors.centerIn: parent
                    text: (root.sink && root.sink.audio && root.sink.audio.muted) ? "󰝟" : "󰕾"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: (root.sink && root.sink.audio && root.sink.audio.muted) ? Theme.love : Theme.rose
                }

                MouseArea {
                    id: outMuteMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.sink && root.sink.audio) {
                            root.sink.audio.muted = !root.sink.audio.muted
                        }
                    }
                }
            }

            Item {
                id: outSlider
                Layout.fillWidth: true
                implicitHeight: 24

                readonly property real fraction: (root.sink && root.sink.audio)
                    ? Math.max(0, Math.min(1, root.sink.audio.volume))
                    : 0

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 3
                    color: Theme.overlay

                    Rectangle {
                        width: parent.width * outSlider.fraction
                        height: parent.height
                        radius: 3
                        color: (root.sink && root.sink.audio && root.sink.audio.muted) ? Theme.muted : Theme.rose
                    }
                }

                Rectangle {
                    width: 14
                    height: 14
                    radius: 7
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, parent.width * outSlider.fraction - width / 2))
                    color: Theme.text
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    function applyVolume(mx) {
                        if (!root.sink || !root.sink.audio) return
                        const v = Math.max(0, Math.min(1, mx / width))
                        root.sink.audio.volume = v
                    }
                    onPressed: (mouse) => applyVolume(mouse.x)
                    onPositionChanged: (mouse) => { if (pressed) applyVolume(mouse.x) }
                }
            }
        }

        // Microphone slider
        RowLayout {
            visible: Boolean(root.source && root.source.audio)
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                implicitWidth: 28
                implicitHeight: 28
                radius: Theme.pillRadius
                color: micMuteMouse.containsMouse ? Theme.itemHover : Theme.surface

                Text {
                    anchors.centerIn: parent
                    text: (root.source && root.source.audio && root.source.audio.muted) ? "󰍭" : "󰍬"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: (root.source && root.source.audio && root.source.audio.muted) ? Theme.love : Theme.iris
                }

                MouseArea {
                    id: micMuteMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.source && root.source.audio) {
                            root.source.audio.muted = !root.source.audio.muted
                        }
                    }
                }
            }

            Item {
                id: micSlider
                Layout.fillWidth: true
                implicitHeight: 24

                readonly property real fraction: (root.source && root.source.audio)
                    ? Math.max(0, Math.min(1, root.source.audio.volume))
                    : 0

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 3
                    color: Theme.overlay

                    Rectangle {
                        width: parent.width * micSlider.fraction
                        height: parent.height
                        radius: 3
                        color: (root.source && root.source.audio && root.source.audio.muted) ? Theme.muted : Theme.iris
                    }
                }

                Rectangle {
                    width: 14
                    height: 14
                    radius: 7
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, parent.width * micSlider.fraction - width / 2))
                    color: Theme.text
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    preventStealing: true
                    function applyMic(mx) {
                        if (!root.source || !root.source.audio) return
                        const v = Math.max(0, Math.min(1, mx / width))
                        root.source.audio.volume = v
                    }
                    onPressed: (mouse) => applyMic(mouse.x)
                    onPositionChanged: (mouse) => { if (pressed) applyMic(mouse.x) }
                }
            }
        }

        // Output devices
        ColumnLayout {
            visible: root.audioSinks.length > 1
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: "Output device"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.muted
            }

            Repeater {
                model: root.audioSinks

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isDefault: root.sink && modelData.id === root.sink.id

                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.pillRadius
                    color: isDefault ? Theme.surface : (sinkMouse.containsMouse ? Theme.itemHover : "transparent")
                    border.width: isDefault ? 1 : 0
                    border.color: Theme.rose

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        text: modelData.nickname || modelData.description || modelData.name
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: isDefault
                        color: isDefault ? Theme.text : Theme.subtle
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: sinkMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Pipewire.preferredDefaultAudioSink = modelData
                    }
                }
            }
        }

        // Input devices
        ColumnLayout {
            visible: root.audioSources.length > 1
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: "Input device"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.muted
            }

            Repeater {
                model: root.audioSources

                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isDefault: root.source && modelData.id === root.source.id

                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.pillRadius
                    color: isDefault ? Theme.surface : (srcMouse.containsMouse ? Theme.itemHover : "transparent")
                    border.width: isDefault ? 1 : 0
                    border.color: Theme.iris

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        text: modelData.nickname || modelData.description || modelData.name
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: isDefault
                        color: isDefault ? Theme.text : Theme.subtle
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: srcMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Pipewire.preferredDefaultAudioSource = modelData
                    }
                }
            }
        }
    }
}
