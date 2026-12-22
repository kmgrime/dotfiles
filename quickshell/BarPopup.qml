import QtQuick
import Quickshell
import Quickshell.Wayland
import "core"

PanelWindow {
    id: popup

    required property var barWindow
    required property Item anchorItem
    property bool open: false
    property bool centerAnchor: false
    property int popupWidth: 300
    default property alias content: contentContainer.data

    signal requestClose()

    visible: open
    screen: barWindow ? barWindow.screen : null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    margins {
        top: Theme.barHeight
    }

    WlrLayershell.namespace: "quickshell-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property real cardX: {
        // Track bar & anchor geometry so alignment stays accurate on resize
        const _w = popup.width
        const _ax = anchorItem ? anchorItem.x : 0
        const _aw = anchorItem ? anchorItem.width : 0
        if (!anchorItem || !barWindow || !barWindow.contentItem) {
            return Math.max(8, _w - popupWidth - 12)
        }
        const offsetX = centerAnchor ? (_aw / 2) : _aw
        const pos = anchorItem.mapToItem(barWindow.contentItem, offsetX, 0)
        const targetX = centerAnchor ? (pos.x - popupWidth / 2) : (pos.x - popupWidth)
        return Math.max(8, Math.min(_w - popupWidth - 8, Math.round(targetX)))
    }

    FocusScope {
        anchors.fill: parent
        focus: popup.open
        Keys.onEscapePressed: popup.requestClose()

        // Clicking anywhere outside the popup card dismisses it
        MouseArea {
            anchors.fill: parent
            onClicked: popup.requestClose()
        }

        Rectangle {
            id: card
            x: popup.cardX
            y: 6
            width: popup.popupWidth
            height: Math.max(60, Math.min(520, Math.max(120, popup.height - 20), contentContainer.childrenRect.height + 28))
            radius: Theme.radius
            color: Theme.popupBg
            border.width: 1
            border.color: Theme.popupBorder
            clip: true

            // Keep clicks on card padding from dismissing the popup
            MouseArea {
                anchors.fill: parent
            }

            Item {
                id: contentContainer
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                height: childrenRect.height
            }
        }
    }
}
