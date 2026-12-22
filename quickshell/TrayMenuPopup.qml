import QtQuick
import QtQuick.Layouts
import Quickshell
import "core"

BarPopup {
    id: root

    property var rootMenu: null
    property string menuTitle: ""
    property var menuStack: []

    readonly property var currentMenu: menuStack.length > 0 ? menuStack[menuStack.length - 1].handle : rootMenu
    readonly property string currentTitle: menuStack.length > 0 ? menuStack[menuStack.length - 1].title : menuTitle

    popupWidth: 230

    onOpenChanged: {
        if (!open) {
            menuStack = []
        }
    }

    onRootMenuChanged: {
        menuStack = []
    }

    function cleanLabel(text) {
        return String(text || "").replace(/&&/g, "\u0000").replace(/&/g, "").replace(/\u0000/g, "&")
    }

    function pushSubmenu(entry) {
        const next = menuStack.slice()
        next.push({ handle: entry, title: cleanLabel(entry.text) })
        menuStack = next
    }

    function popSubmenu() {
        if (menuStack.length === 0) return
        const next = menuStack.slice(0, menuStack.length - 1)
        menuStack = next
    }

    QsMenuOpener {
        id: opener
        menu: root.open ? root.currentMenu : null
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        // Optional header / submenu back button
        RowLayout {
            visible: root.menuStack.length > 0 || root.currentTitle.length > 0
            Layout.fillWidth: true
            Layout.bottomMargin: 4
            spacing: 6

            Rectangle {
                visible: root.menuStack.length > 0
                implicitWidth: 24
                implicitHeight: 24
                radius: Theme.pillRadius
                color: backMouse.containsMouse ? Theme.itemHover : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅁"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: Theme.text
                }

                MouseArea {
                    id: backMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.popSubmenu()
                }
            }

            Text {
                Layout.fillWidth: true
                text: root.currentTitle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                font.bold: true
                color: Theme.subtle
                elide: Text.ElideRight
            }
        }

        // Menu entries
        Repeater {
            model: opener.children

            delegate: Item {
                id: rowItem
                required property QsMenuEntry modelData

                Layout.fillWidth: true
                implicitHeight: modelData.isSeparator ? 9 : 30

                // Separator line
                Rectangle {
                    visible: modelData.isSeparator
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Theme.highlightMed
                    opacity: 0.7
                }

                // Actionable / submenu row
                Rectangle {
                    visible: !modelData.isSeparator
                    anchors.fill: parent
                    radius: Theme.pillRadius
                    color: (modelData.enabled && itemMouse.containsMouse) ? Theme.itemHover : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        // Check / radio indicator
                        Text {
                            visible: modelData.buttonType !== QsMenuButtonType.None
                            text: {
                                if (modelData.buttonType === QsMenuButtonType.RadioButton) {
                                    return modelData.checkState === Qt.Checked ? "󰄯" : "󰄰"
                                }
                                return modelData.checkState === Qt.Checked ? "󰄬" : "󰄱"
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSize
                            color: modelData.checkState === Qt.Checked ? Theme.rose : Theme.muted
                        }

                        // Entry icon (if provided)
                        Image {
                            visible: modelData.icon && modelData.icon.length > 0 && modelData.buttonType === QsMenuButtonType.None
                            source: modelData.icon || ""
                            sourceSize.width: 15
                            sourceSize.height: 15
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            fillMode: Image.PreserveAspectFit
                        }

                        // Label
                        Text {
                            Layout.fillWidth: true
                            text: root.cleanLabel(modelData.text)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: modelData.enabled ? Theme.text : Theme.muted
                            elide: Text.ElideRight
                        }

                        // Submenu indicator
                        Text {
                            visible: modelData.hasChildren
                            text: "󰅂"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSize
                            color: Theme.subtle
                        }
                    }

                    MouseArea {
                        id: itemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: modelData.enabled
                        cursorShape: modelData.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (modelData.hasChildren) {
                                root.pushSubmenu(modelData)
                            } else {
                                modelData.triggered()
                                root.requestClose()
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: opener.children.values.length === 0
            text: "No menu actions"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.muted
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            Layout.bottomMargin: 4
        }
    }
}
