import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#191724"

    property string fontFamily: config.font || "JetBrainsMono Nerd Font"
    property string selectedUser: ""
    property string selectedDisplayName: ""
    property string selectedIcon: ""
    property bool promptingPassword: false
    property string errorText: ""
    property bool loggingIn: false
    property int sessionIndex: 0
    property int highlightedUserIndex: 0

    function selectUser(uname, dname, uicon) {
        selectedUser = uname
        selectedDisplayName = (dname && dname.length > 0) ? dname : uname
        selectedIcon = uicon || ""
        errorText = ""
        passwordField.text = ""
        promptingPassword = true
        passwordFocusTimer.restart()
    }

    function backToUsers() {
        promptingPassword = false
        loggingIn = false
        errorText = ""
        passwordField.text = ""
        root.forceActiveFocus()
    }

    function doLogin() {
        if (loggingIn || selectedUser === "") {
            return
        }
        loggingIn = true
        errorText = ""
        sddm.login(selectedUser, passwordField.text, sessionIndex)
    }

    Component.onCompleted: {
        if (sessionModel.lastIndex >= 0) {
            sessionIndex = sessionModel.lastIndex
        } else {
            var hyprIdx = sessionBox.find("Hyprland")
            sessionIndex = hyprIdx >= 0 ? hyprIdx : 0
        }
        if (userModel.lastIndex >= 0 && userModel.lastIndex < userModel.count) {
            highlightedUserIndex = userModel.lastIndex
        }
        if (primaryScreen) {
            root.forceActiveFocus()
        }
    }

    Timer {
        id: passwordFocusTimer
        interval: 20
        repeat: false
        onTriggered: passwordField.forceActiveFocus()
    }

    Timer {
        id: clockTimer
        interval: 1000
        running: primaryScreen
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            var now = new Date()
            timeLabel.text = Qt.formatTime(now, "HH:mm")
            dateLabel.text = Qt.formatDate(now, "dddd, d MMMM")
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            loggingIn = false
            errorText = "Incorrect password. Try again."
            passwordField.text = ""
            passwordField.forceActiveFocus()
        }
        function onLoginSucceeded() {
            loggingIn = false
            errorText = ""
        }
    }

    Keys.onPressed: function(event) {
        if (!primaryScreen || promptingPassword) {
            return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (userListView.count > 0) {
                var item = userListView.itemAtIndex(highlightedUserIndex)
                if (item && item.activateUser) {
                    item.activateUser()
                    event.accepted = true
                }
            }
        } else if (event.key === Qt.Key_Down) {
            if (userListView.count > 0) {
                highlightedUserIndex = (highlightedUserIndex + 1) % userListView.count
                event.accepted = true
            }
        } else if (event.key === Qt.Key_Up) {
            if (userListView.count > 0) {
                highlightedUserIndex = (highlightedUserIndex - 1 + userListView.count) % userListView.count
                event.accepted = true
            }
        }
    }

    // Wallpaper on every connected screen
    Image {
        anchors.fill: parent
        source: config.background
        fillMode: Image.PreserveAspectCrop
        smooth: true
    }

    // Subtle Rose Pine overlay
    Rectangle {
        anchors.fill: parent
        color: "#66191724"
    }

    // Login UI only on the primary screen (DP-2)
    Item {
        anchors.fill: parent
        visible: primaryScreen

        // Top clock and date
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.max(48, parent.height * 0.09)
            spacing: 6

            Text {
                id: timeLabel
                anchors.horizontalCenter: parent.horizontalCenter
                color: "#e0def4"
                font.family: root.fontFamily
                font.pixelSize: 64
                font.weight: Font.DemiBold
            }

            Text {
                id: dateLabel
                anchors.horizontalCenter: parent.horizontalCenter
                color: "#c4a7e7"
                font.family: root.fontFamily
                font.pixelSize: 18
            }
        }

        // Centered Rose Pine login card
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 420
            implicitHeight: cardContent.implicitHeight + 56
            height: Math.min(implicitHeight, parent.height * 0.7)
            radius: 16
            color: "#ee1f1d2e"
            border.width: 2
            border.color: "#cc6e6a86"

            ColumnLayout {
                id: cardContent
                anchors.fill: parent
                anchors.margins: 28
                spacing: 16

                // Step 1: Clickable user list
                ColumnLayout {
                    visible: !root.promptingPassword
                    Layout.fillWidth: true
                    spacing: 14

                    Text {
                        text: "Select user"
                        color: "#908caa"
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        Layout.alignment: Qt.AlignHCenter
                    }

                    ListView {
                        id: userListView
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, 340)
                        model: userModel
                        spacing: 10
                        clip: true

                        delegate: Rectangle {
                            id: userTile
                            width: userListView.width
                            height: 68
                            radius: 12
                            property bool isHighlighted: index === root.highlightedUserIndex
                            property string uName: model.name || ""
                            property string uReal: (model.realName && model.realName.length > 0) ? model.realName : uName
                            property string uIcon: model.icon || ""

                            function activateUser() {
                                root.highlightedUserIndex = index
                                root.selectUser(uName, uReal, uIcon)
                            }

                            color: tileMouse.containsMouse ? "#312d47" : (isHighlighted ? "#26233a" : "#1d1b2b")
                            border.width: (tileMouse.containsMouse || isHighlighted) ? 2 : 1
                            border.color: (tileMouse.containsMouse || isHighlighted) ? "#ebbcba" : "#403d52"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 16
                                spacing: 14

                                Rectangle {
                                    width: 44
                                    height: 44
                                    radius: 8
                                    color: "#26233a"
                                    border.width: 1
                                    border.color: "#ebbcba"
                                    clip: true

                                    Image {
                                        id: avatarImg
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        source: userTile.uIcon
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        visible: status === Image.Ready
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: avatarImg.status !== Image.Ready
                                        text: userTile.uReal.length > 0 ? userTile.uReal.charAt(0).toUpperCase() : "?"
                                        color: "#ebbcba"
                                        font.family: root.fontFamily
                                        font.pixelSize: 20
                                        font.bold: true
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        text: userTile.uReal
                                        color: "#e0def4"
                                        font.family: root.fontFamily
                                        font.pixelSize: 16
                                        font.bold: true
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        visible: userTile.uReal !== userTile.uName
                                        text: userTile.uName
                                        color: "#908caa"
                                        font.family: root.fontFamily
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Text {
                                    text: "›"
                                    color: (tileMouse.containsMouse || userTile.isHighlighted) ? "#ebbcba" : "#6e6a86"
                                    font.family: root.fontFamily
                                    font.pixelSize: 24
                                }
                            }

                            MouseArea {
                                id: tileMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: userTile.activateUser()
                            }
                        }
                    }
                }

                // Step 2: Password prompt for clicked user
                ColumnLayout {
                    visible: root.promptingPassword
                    Layout.fillWidth: true
                    spacing: 14

                    Column {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 10

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 72
                            height: 72
                            radius: 12
                            color: "#26233a"
                            border.width: 2
                            border.color: "#ebbcba"
                            clip: true

                            Image {
                                id: selectedAvatarImg
                                anchors.fill: parent
                                anchors.margins: 2
                                source: root.selectedIcon
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                visible: status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: selectedAvatarImg.status !== Image.Ready
                                text: root.selectedDisplayName.length > 0 ? root.selectedDisplayName.charAt(0).toUpperCase() : "?"
                                color: "#ebbcba"
                                font.family: root.fontFamily
                                font.pixelSize: 30
                                font.bold: true
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.selectedDisplayName
                            color: "#e0def4"
                            font.family: root.fontFamily
                            font.pixelSize: 18
                            font.bold: true
                        }
                    }

                    TextField {
                        id: passwordField
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        echoMode: TextInput.Password
                        placeholderText: "Password"
                        placeholderTextColor: "#6e6a86"
                        color: "#e0def4"
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        leftPadding: 14
                        rightPadding: 14
                        enabled: !root.loggingIn

                        background: Rectangle {
                            radius: 10
                            color: "#26233a"
                            border.width: passwordField.activeFocus ? 2 : 1
                            border.color: passwordField.activeFocus ? "#ebbcba" : "#6e6a86"
                        }

                        Keys.onReturnPressed: root.doLogin()
                        Keys.onEnterPressed: root.doLogin()
                        Keys.onEscapePressed: root.backToUsers()
                    }

                    Text {
                        visible: keyboard.capsLock
                        text: "Caps Lock is on"
                        color: "#f6c177"
                        font.family: root.fontFamily
                        font.pixelSize: 12
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        visible: root.errorText !== ""
                        text: root.errorText
                        color: "#eb6f92"
                        font.family: root.fontFamily
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Button {
                            text: "← Users"
                            Layout.preferredHeight: 40
                            Layout.preferredWidth: 110
                            enabled: !root.loggingIn
                            onClicked: root.backToUsers()

                            contentItem: Text {
                                text: parent.text
                                color: "#e0def4"
                                font.family: root.fontFamily
                                font.pixelSize: 13
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 10
                                color: parent.hovered ? "#312d47" : "#26233a"
                                border.width: 1
                                border.color: "#524f67"
                            }
                        }

                        Button {
                            text: root.loggingIn ? "Signing in..." : "Sign in"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            enabled: !root.loggingIn
                            onClicked: root.doLogin()

                            contentItem: Text {
                                text: parent.text
                                color: "#191724"
                                font.family: root.fontFamily
                                font.pixelSize: 14
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                radius: 10
                                color: parent.hovered ? "#c4a7e7" : "#ebbcba"
                            }
                        }
                    }
                }
            }
        }

        // Bottom bar: Session selector (left) + Power actions (right)
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 28

            ComboBox {
                id: sessionBox
                model: sessionModel
                textRole: "name"
                currentIndex: root.sessionIndex
                implicitWidth: 230
                implicitHeight: 38
                onActivated: function(idx) {
                    root.sessionIndex = idx
                    if (root.promptingPassword) {
                        passwordField.forceActiveFocus()
                    }
                }

                contentItem: Text {
                    leftPadding: 12
                    rightPadding: 28
                    text: sessionBox.displayText
                    color: "#e0def4"
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }

                background: Rectangle {
                    radius: 10
                    color: "#dd1f1d2e"
                    border.width: 1
                    border.color: sessionBox.hovered ? "#ebbcba" : "#524f67"
                }

                popup: Popup {
                    y: -height - 6
                    width: sessionBox.width
                    padding: 4
                    contentItem: ListView {
                        clip: true
                        implicitHeight: contentHeight
                        model: sessionBox.popup.visible ? sessionBox.delegateModel : null
                    }
                    background: Rectangle {
                        radius: 10
                        color: "#f21f1d2e"
                        border.width: 1
                        border.color: "#ebbcba"
                    }
                }

                delegate: ItemDelegate {
                    width: sessionBox.width - 8
                    height: 36
                    highlighted: sessionBox.highlightedIndex === index
                    contentItem: Text {
                        text: model.name
                        color: parent.highlighted ? "#191724" : "#e0def4"
                        font.family: root.fontFamily
                        font.pixelSize: 13
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }
                    background: Rectangle {
                        radius: 6
                        color: parent.highlighted ? "#ebbcba" : "transparent"
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Row {
                spacing: 10

                Button {
                    visible: sddm.canReboot
                    text: "Reboot"
                    implicitHeight: 38
                    implicitWidth: 96
                    onClicked: sddm.reboot()

                    contentItem: Text {
                        text: parent.text
                        color: "#e0def4"
                        font.family: root.fontFamily
                        font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 10
                        color: parent.hovered ? "#312d47" : "#dd1f1d2e"
                        border.width: 1
                        border.color: parent.hovered ? "#ebbcba" : "#524f67"
                    }
                }

                Button {
                    visible: sddm.canPowerOff
                    text: "Power Off"
                    implicitHeight: 38
                    implicitWidth: 110
                    onClicked: sddm.powerOff()

                    contentItem: Text {
                        text: parent.text
                        color: "#eb6f92"
                        font.family: root.fontFamily
                        font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }

                    background: Rectangle {
                        radius: 10
                        color: parent.hovered ? "#3a2232" : "#dd1f1d2e"
                        border.width: 1
                        border.color: parent.hovered ? "#eb6f92" : "#524f67"
                    }
                }
            }
        }
    }
}
