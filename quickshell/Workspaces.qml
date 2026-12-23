import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import "core"

RowLayout {
    id: root

    property var monitor: null
    spacing: 4

    readonly property var visibleWorkspaces: {
        const all = Hyprland.workspaces.values
        const list = []
        for (let i = 0; i < all.length; i++) {
            const ws = all[i]
            if (!ws || typeof ws.id !== "number" || ws.id <= 0) continue
            if (root.monitor && ws.monitor && ws.monitor !== root.monitor) continue
            list.push(ws)
        }
        list.sort((a, b) => a.id - b.id)
        return list
    }

    Repeater {
        model: root.visibleWorkspaces

        delegate: Rectangle {
            id: pill
            required property var modelData

            readonly property bool isActive: modelData.active
            readonly property bool isUrgent: modelData.urgent

            implicitHeight: 20
            implicitWidth: Math.max(isActive ? 28 : 20, label.implicitWidth + 12)
            radius: Theme.pillRadius

            color: {
                if (isUrgent) return Theme.love
                if (isActive) return Theme.rose
                if (hoverArea.containsMouse) return Theme.barHover
                return Qt.alpha(Theme.surface, 0.55)
            }

            Behavior on implicitWidth { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120 } }

            Text {
                id: label
                anchors.centerIn: parent
                text: modelData.name || String(modelData.id)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                font.bold: pill.isActive
                color: (pill.isActive || pill.isUrgent) ? Theme.base : Theme.text
            }

            MouseArea {
                id: hoverArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: modelData.activate()
            }
        }
    }
}
