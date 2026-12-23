import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.Notifications
import "core"

Scope {
    id: root

    property bool dnd: false
    property int defaultTimeoutMs: 5000
    property int maxVisible: 5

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

    function accentFor(urgency) {
        if (urgency === NotificationUrgency.Critical) return Theme.love
        if (urgency === NotificationUrgency.Low) return Theme.subtle
        return Theme.iris
    }

    function timeoutMs(notif) {
        if (!notif) return defaultTimeoutMs
        if (notif.urgency === NotificationUrgency.Critical) return 0
        if (notif.expireTimeout === 0) return 0
        if (notif.expireTimeout > 0) {
            // Quickshell exposes expireTimeout in seconds (double); guard ms values too.
            const raw = notif.expireTimeout
            return Math.round(raw < 1000 ? raw * 1000 : raw)
        }
        return defaultTimeoutMs
    }

    function iconSource(notif) {
        if (!notif) return ""
        if (notif.image && notif.image.length > 0) return notif.image
        if (notif.appIcon && notif.appIcon.length > 0) {
            if (notif.appIcon.startsWith("/") || notif.appIcon.startsWith("file://")) {
                return notif.appIcon
            }
            return Quickshell.iconPath(notif.appIcon, true)
        }
        return ""
    }

    NotificationServer {
        id: server

        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: false
        actionsSupported: true
        imageSupported: true

        onNotification: (notif) => {
            if (root.dnd && notif.urgency !== NotificationUrgency.Critical) {
                notif.expire()
                return
            }
            notif.tracked = true
        }
    }

    IpcHandler {
        target: "notifications"

        function dismissAll(): void {
            const items = server.trackedNotifications.values.slice()
            for (let i = 0; i < items.length; i++) {
                if (items[i]) items[i].dismiss()
            }
        }

        function toggleDnd(): string {
            root.dnd = !root.dnd
            return root.dnd ? "on" : "off"
        }

        function dndState(): string {
            return root.dnd ? "on" : "off"
        }
    }

    PanelWindow {
        id: notifWin

        readonly property int totalCount: server.trackedNotifications.values.length
        visible: totalCount > 0
        screen: root.targetScreen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            right: true
        }

        margins {
            top: Theme.barHeight + 10
            right: 12
        }

        implicitWidth: 344
        implicitHeight: Math.max(1, listCol.implicitHeight)

        WlrLayershell.namespace: "quickshell-notifications"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        ColumnLayout {
            id: listCol
            width: parent.width
            spacing: 8

            Repeater {
                id: notifRepeater
                model: server.trackedNotifications

                delegate: Rectangle {
                    id: toast

                    required property Notification modelData
                    required property int index

                    readonly property color accent: root.accentFor(modelData.urgency)
                    readonly property string resolvedIcon: root.iconSource(modelData)
                    readonly property int expireMs: root.timeoutMs(modelData)

                    visible: index >= Math.max(0, notifRepeater.count - root.maxVisible)
                    Layout.fillWidth: true
                    implicitHeight: visible ? contentCol.implicitHeight + 20 : 0

                    radius: Theme.radius
                    color: Theme.popupBg
                    border.width: 1
                    border.color: cardMouse.containsMouse ? Theme.rose : accent

                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    Timer {
                        interval: toast.expireMs > 0 ? toast.expireMs : root.defaultTimeoutMs
                        running: toast.visible && toast.expireMs > 0 && !cardMouse.containsMouse
                        repeat: false
                        onTriggered: toast.modelData.expire()
                    }

                    MouseArea {
                        id: cardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: toast.modelData.dismiss()
                    }

                    ColumnLayout {
                        id: contentCol
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 10
                        }
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Item {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignTop

                                IconImage {
                                    id: appImg
                                    anchors.fill: parent
                                    source: toast.resolvedIcon
                                    visible: source.toString().length > 0
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: !appImg.visible
                                    text: toast.modelData.urgency === NotificationUrgency.Critical ? "󰀪" : "󰂚"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 18
                                    color: toast.accent
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        Layout.fillWidth: true
                                        text: toast.modelData.appName || "Notification"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: toast.accent
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }

                                    Text {
                                        text: "󰅖"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: closeMouse.containsMouse ? Theme.love : Theme.muted

                                        MouseArea {
                                            id: closeMouse
                                            anchors.fill: parent
                                            anchors.margins: -4
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: toast.modelData.dismiss()
                                        }
                                    }
                                }

                                Text {
                                    visible: text.length > 0
                                    Layout.fillWidth: true
                                    text: toast.modelData.summary || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSize
                                    font.bold: true
                                    color: Theme.text
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }

                                Text {
                                    visible: text.length > 0
                                    Layout.fillWidth: true
                                    text: toast.modelData.body || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.subtle
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 4
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                }
                            }
                        }

                        RowLayout {
                            visible: toast.modelData.actions && toast.modelData.actions.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: toast.modelData.actions

                                delegate: Rectangle {
                                    required property NotificationAction modelData

                                    Layout.fillWidth: true
                                    implicitHeight: 26
                                    radius: Theme.pillRadius
                                    color: actionMouse.containsMouse ? Theme.highlightMed : Theme.overlay

                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 12
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData.text || modelData.identifier
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.text
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                    }

                                    MouseArea {
                                        id: actionMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            modelData.invoke()
                                            if (!toast.modelData.resident) {
                                                toast.modelData.dismiss()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
