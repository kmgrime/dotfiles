import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import "core"

Scope {
    id: root

    property bool open: false
    property string query: ""
    property int selectedIndex: 0

    function show() {
        query = ""
        selectedIndex = 0
        open = true
        focusTimer.restart()
    }

    function hide() {
        open = false
        query = ""
        selectedIndex = 0
    }

    function toggle() {
        if (open) hide()
        else show()
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle() }
        function open(): void { root.show() }
        function close(): void { root.hide() }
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

    readonly property var filteredApps: {
        if (!root.open) return []
        const all = DesktopEntries.applications.values
        const q = root.query.trim().toLowerCase()
        const scored = []

        for (let i = 0; i < all.length; i++) {
            const app = all[i]
            if (!app || app.noDisplay) continue

            const name = (app.name || "").toLowerCase()
            const generic = (app.genericName || "").toLowerCase()
            const comment = (app.comment || "").toLowerCase()
            const keywords = (app.keywords || []).join(" ").toLowerCase()

            if (q.length === 0) {
                scored.push({ app: app, score: 0, name: name })
                continue
            }

            let score = -1
            if (name === q) score = 0
            else if (name.startsWith(q)) score = 1
            else if (name.indexOf(q) !== -1) score = 2
            else if (generic.indexOf(q) !== -1) score = 3
            else if (keywords.indexOf(q) !== -1) score = 4
            else if (comment.indexOf(q) !== -1) score = 5

            if (score >= 0) {
                scored.push({ app: app, score: score, name: name })
            }
        }

        scored.sort((a, b) => {
            if (a.score !== b.score) return a.score - b.score
            return a.name.localeCompare(b.name)
        })

        const out = []
        const limit = Math.min(scored.length, 40)
        for (let i = 0; i < limit; i++) out.push(scored[i].app)
        return out
    }

    onFilteredAppsChanged: {
        if (selectedIndex >= filteredApps.length) {
            selectedIndex = Math.max(0, filteredApps.length - 1)
        }
    }

    function launchSelected() {
        if (filteredApps.length === 0) return
        const idx = Math.max(0, Math.min(selectedIndex, filteredApps.length - 1))
        launchApp(filteredApps[idx])
    }

    function launchApp(app) {
        if (!app) return
        hide()
        if (app.runInTerminal && app.command && app.command.length > 0) {
            const cmd = ["ghostty", "-e"].concat(app.command)
            Quickshell.execDetached(cmd)
        } else {
            app.execute()
        }
    }

    Timer {
        id: focusTimer
        interval: 10
        repeat: false
        onTriggered: {
            searchInput.text = ""
            searchInput.forceActiveFocus()
        }
    }

    PanelWindow {
        id: overlay

        visible: root.open
        screen: root.targetScreen
        color: Qt.alpha(Theme.base, 0.35)
        exclusionMode: ExclusionMode.Ignore

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.namespace: "quickshell-launcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            onClicked: root.hide()
        }

        Rectangle {
            id: card
            width: 520
            height: Math.min(440, searchBox.implicitHeight + 34 + (root.filteredApps.length > 0 ? Math.min(340, root.filteredApps.length * 46) : 44))
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.round(parent.height * 0.16)
            radius: Theme.radius
            color: Theme.popupBg
            border.width: 1
            border.color: Theme.rose

            // Prevent clicks inside card from dismissing overlay
            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // Search input
                Rectangle {
                    id: searchBox
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: Theme.pillRadius
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.highlightMed

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Text {
                            text: "󰍉"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.iconSize + 1
                            color: Theme.rose
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: Theme.text
                            selectionColor: Theme.highlightMed
                            selectedTextColor: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSize + 1
                            clip: true

                            onTextChanged: {
                                root.query = text
                                root.selectedIndex = 0
                            }

                            Keys.onEscapePressed: root.hide()
                            Keys.onReturnPressed: root.launchSelected()
                            Keys.onEnterPressed: root.launchSelected()
                            Keys.onDownPressed: {
                                if (root.filteredApps.length > 0) {
                                    root.selectedIndex = (root.selectedIndex + 1) % root.filteredApps.length
                                    appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                }
                            }
                            Keys.onUpPressed: {
                                if (root.filteredApps.length > 0) {
                                    root.selectedIndex = (root.selectedIndex - 1 + root.filteredApps.length) % root.filteredApps.length
                                    appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                }
                            }
                            Keys.onTabPressed: {
                                if (root.filteredApps.length > 0) {
                                    root.selectedIndex = (root.selectedIndex + 1) % root.filteredApps.length
                                    appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                }
                            }
                            Keys.onBacktabPressed: {
                                if (root.filteredApps.length > 0) {
                                    root.selectedIndex = (root.selectedIndex - 1 + root.filteredApps.length) % root.filteredApps.length
                                    appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                }
                            }
                            Keys.onPressed: (event) => {
                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_N) {
                                    if (root.filteredApps.length > 0) {
                                        root.selectedIndex = (root.selectedIndex + 1) % root.filteredApps.length
                                        appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                    }
                                    event.accepted = true
                                } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) {
                                    if (root.filteredApps.length > 0) {
                                        root.selectedIndex = (root.selectedIndex - 1 + root.filteredApps.length) % root.filteredApps.length
                                        appList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
                                    }
                                    event.accepted = true
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: searchInput.text.length === 0
                                text: "Search applications..."
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize + 1
                                color: Theme.muted
                            }
                        }
                    }
                }

                // App results
                ListView {
                    id: appList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.filteredApps.length > 0
                    clip: true
                    spacing: 4
                    model: root.filteredApps

                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === root.selectedIndex

                        width: ListView.view.width
                        implicitHeight: 42
                        radius: Theme.pillRadius
                        color: selected ? Theme.overlay : (itemMouse.containsMouse ? Theme.surface : "transparent")
                        border.width: selected ? 1 : 0
                        border.color: Theme.iris

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            IconImage {
                                implicitWidth: 24
                                implicitHeight: 24
                                source: modelData.icon ? Quickshell.iconPath(modelData.icon, true) : ""
                                visible: source.toString().length > 0
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                Text {
                                    text: modelData.name || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSize
                                    font.bold: selected
                                    color: selected ? Theme.text : Theme.subtle
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: (modelData.genericName || modelData.comment || "").length > 0
                                    text: modelData.genericName || modelData.comment || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.muted
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedIndex = index
                            onClicked: root.launchApp(modelData)
                        }
                    }
                }

                Text {
                    visible: root.filteredApps.length === 0
                    text: "No matching applications"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.muted
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8
                    Layout.bottomMargin: 8
                }
            }
        }
    }
}
