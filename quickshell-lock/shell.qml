import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import "qrcodegen.mjs" as QR
import "himmelblau.mjs" as HB

ShellRoot {
    id: root

    // Rose Pine Main palette
    readonly property color colBase:         "#191724"
    readonly property color colSurface:      "#1f1d2e"
    readonly property color colOverlay:      "#26233a"
    readonly property color colMuted:        "#6e6a86"
    readonly property color colSubtle:       "#908caa"
    readonly property color colText:         "#e0def4"
    readonly property color colLove:         "#eb6f92"
    readonly property color colGold:         "#f6c177"
    readonly property color colRose:         "#ebbcba"
    readonly property color colFoam:         "#9ccfd8"
    readonly property color colIris:         "#c4a7e7"
    readonly property color colHighlightMed: "#403d52"
    readonly property string fontFamily:     "JetBrainsMono Nerd Font"

    readonly property string username: Quickshell.env("USER") || ""
    readonly property string wallpaperPath: "file://" + Quickshell.env("HOME") + "/.config/background"

    // Shared PAM conversation state across all monitors
    property string inputBuffer: ""
    property string promptText: "Connecting..."
    property string infoText: ""
    property string errorText: ""
    property string qrPayload: ""
    property string qrCaption: ""
    property string userCode: ""
    property var hbState: null
    property bool busy: false
    property bool unlocked: false
    property bool manualRestart: false

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    function clearPamUi(keepError) {
        inputBuffer = ""
        infoText = ""
        qrPayload = ""
        qrCaption = ""
        userCode = ""
        hbState = null
        if (!keepError) errorText = ""
    }

    function startAuth() {
        if (unlocked) return
        restartTimer.stop()
        manualRestart = false
        busy = false
        promptText = "Connecting..."
        if (!pam.active) {
            const ok = pam.start()
            if (!ok) {
                errorText = "Failed to start PAM session"
            }
        }
    }

    function restartAuth() {
        if (unlocked) return
        restartTimer.stop()
        clearPamUi(false)
        if (pam.active) {
            manualRestart = true
            pam.abort()
        } else {
            startAuth()
        }
    }

    function submitInput() {
        if (unlocked) return
        if (!pam.active) {
            clearPamUi(false)
            startAuth()
            return
        }
        if (!pam.responseRequired) return
        const value = inputBuffer
        inputBuffer = ""
        errorText = ""
        busy = true
        pam.respond(value)
    }

    PamContext {
        id: pam
        // Uses /etc/pam.d/hyprlock (supports standard PAM, 2FA, and Himmelblau)
        config: "hyprlock"

        onPamMessage: {
            if (pam.responseRequired) {
                root.busy = false
                const cleanPrompt = (pam.message || "").trim().replace(/:$/, "")
                root.promptText = cleanPrompt.length > 0 ? cleanPrompt : "Password"
            } else if (pam.messageIsError) {
                root.errorText = (pam.message || "").trim()
            } else if (pam.message && pam.message.trim().length > 0) {
                root.hbState = HB.parseInfoMessage(pam.message, root.hbState)
                root.infoText = root.hbState.infoText
                root.qrPayload = root.hbState.qrPayload
                root.qrCaption = root.hbState.qrCaption
                root.userCode = root.hbState.userCode
            }
        }

        onCompleted: (result) => {
            root.busy = false
            if (result === PamResult.Success) {
                root.unlocked = true
                root.errorText = ""
                sessionLock.locked = false
                quitTimer.start()
                return
            }

            if (root.manualRestart) {
                root.manualRestart = false
                restartTimer.interval = 150
                restartTimer.start()
                return
            }

            if (root.errorText.length === 0) {
                if (result === PamResult.MaxTries) {
                    root.errorText = "Too many attempts — retrying..."
                } else if (result === PamResult.Error) {
                    root.errorText = "Authentication error — retrying..."
                } else {
                    root.errorText = "Authentication failed"
                }
            }

            root.clearPamUi(true)
            restartTimer.interval = 900
            restartTimer.start()
        }

        onError: (err) => {
            root.busy = false
            if (!root.manualRestart) {
                const errName = (typeof PamError !== "undefined" && PamError.toString) ? PamError.toString(err) : String(err)
                root.errorText = "PAM error: " + errName
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 900
        repeat: false
        onTriggered: root.startAuth()
    }

    Timer {
        id: quitTimer
        interval: 250
        repeat: false
        onTriggered: Qt.quit()
    }

    Component.onCompleted: {
        sessionLock.locked = true
        root.startAuth()
    }

    WlSessionLock {
        id: sessionLock
        locked: false

        WlSessionLockSurface {
            id: surface
            color: root.colBase

            FocusScope {
                id: lockScope
                anchors.fill: parent
                focus: true

                Keys.onPressed: (event) => {
                    if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_R) {
                        root.restartAuth()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Escape) {
                        root.inputBuffer = ""
                        event.accepted = true
                    }
                }

                // Wallpaper background + dark Rose Pine scrim
                Image {
                    anchors.fill: parent
                    source: root.wallpaperPath
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }

                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(root.colBase, 0.80)
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (pam.responseRequired) {
                            authInput.forceActiveFocus()
                        } else {
                            lockScope.forceActiveFocus()
                        }
                    }
                }

                // Main centered column
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 80, 460)
                    spacing: 18

                    // Time & date
                    ColumnLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 4

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: Qt.formatDateTime(clock.date, "HH:mm")
                            font.family: root.fontFamily
                            font.pixelSize: 68
                            font.bold: true
                            color: root.colText
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
                            font.family: root.fontFamily
                            font.pixelSize: 18
                            color: root.colSubtle
                        }
                    }

                    // Auth card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: cardCol.implicitHeight + 44
                        radius: 14
                        color: Qt.alpha(root.colSurface, 0.94)
                        border.width: 2
                        border.color: {
                            if (root.errorText.length > 0) return root.colLove
                            if (root.busy) return root.colFoam
                            return root.colRose
                        }
                        Behavior on border.color { ColorAnimation { duration: 150 } }

                        ColumnLayout {
                            id: cardCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 22
                            spacing: 14

                            // User header
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.username
                                font.family: root.fontFamily
                                font.pixelSize: 14
                                font.bold: true
                                color: root.colIris
                                visible: root.username.length > 0
                            }

                            // PAM_TEXT_INFO banner (MFA number match, FIDO, device flow, etc.)
                            Rectangle {
                                visible: root.infoText.length > 0
                                Layout.fillWidth: true
                                implicitHeight: infoLabel.implicitHeight + 20
                                radius: 10
                                color: Qt.alpha(root.colOverlay, 0.95)
                                border.width: 1
                                border.color: root.colHighlightMed

                                Text {
                                    id: infoLabel
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 12
                                    text: root.infoText
                                    font.family: root.fontFamily
                                    font.pixelSize: 13
                                    color: root.colText
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            // Scannable QR code (Device Auth Grant, TOTP, FIDO caBLE)
                            ColumnLayout {
                                visible: root.qrPayload.length > 0
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 196
                                    height: 196
                                    radius: 10
                                    color: "#ffffff"

                                    Canvas {
                                        id: qrCanvas
                                        anchors.centerIn: parent
                                        width: 176
                                        height: 176

                                        property string payload: root.qrPayload
                                        onPayloadChanged: requestPaint()

                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            if (!payload) return
                                            try {
                                                const qr = QR.QrCode.encodeText(payload, QR.Ecc.LOW)
                                                const border = 2
                                                const modules = qr.size + border * 2
                                                const cell = Math.floor(Math.min(width, height) / modules)
                                                const drawSize = cell * modules
                                                const offsetX = Math.floor((width - drawSize) / 2)
                                                const offsetY = Math.floor((height - drawSize) / 2)

                                                ctx.fillStyle = "#ffffff"
                                                ctx.fillRect(0, 0, width, height)
                                                ctx.fillStyle = "#000000"
                                                for (let y = 0; y < qr.size; y++) {
                                                    for (let x = 0; x < qr.size; x++) {
                                                        if (qr.getModule(x, y)) {
                                                            ctx.fillRect(offsetX + (x + border) * cell, offsetY + (y + border) * cell, cell, cell)
                                                        }
                                                    }
                                                }
                                            } catch (e) {
                                                console.warn("QR render error:", e)
                                            }
                                        }
                                    }
                                }

                                Text {
                                    visible: root.userCode.length > 0
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.userCode
                                    font.family: root.fontFamily
                                    font.pixelSize: 22
                                    font.bold: true
                                    font.letterSpacing: 2
                                    color: root.colGold
                                }

                                Text {
                                    visible: root.qrCaption.length > 0
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.qrCaption
                                    font.family: root.fontFamily
                                    font.pixelSize: 12
                                    color: root.colSubtle
                                }
                            }

                            // Active PAM prompt label
                            Text {
                                visible: pam.responseRequired || root.busy
                                Layout.fillWidth: true
                                text: root.busy ? "Authenticating..." : root.promptText
                                font.family: root.fontFamily
                                font.pixelSize: 13
                                color: root.busy ? root.colFoam : root.colSubtle
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                            }

                            // Input box (active when PAM requests input)
                            Rectangle {
                                visible: pam.responseRequired
                                Layout.fillWidth: true
                                implicitHeight: 46
                                radius: 10
                                color: root.colBase
                                border.width: 2
                                border.color: authInput.activeFocus ? root.colIris : root.colHighlightMed

                                TextInput {
                                    id: authInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: TextInput.AlignVCenter
                                    horizontalAlignment: TextInput.AlignHCenter
                                    font.family: root.fontFamily
                                    font.pixelSize: 15
                                    color: root.colText
                                    selectionColor: root.colHighlightMed
                                    selectedTextColor: root.colText
                                    echoMode: pam.responseVisible ? TextInput.Normal : TextInput.Password
                                    passwordCharacter: "•"
                                    clip: true
                                    focus: true

                                    onTextEdited: {
                                        root.inputBuffer = text
                                        if (root.errorText.length > 0) root.errorText = ""
                                    }

                                    onAccepted: root.submitInput()

                                    Keys.onEscapePressed: {
                                        root.inputBuffer = ""
                                    }

                                    Keys.onPressed: (event) => {
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U) {
                                            root.inputBuffer = ""
                                            event.accepted = true
                                        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_R) {
                                            root.restartAuth()
                                            event.accepted = true
                                        }
                                    }

                                    Component.onCompleted: {
                                        text = root.inputBuffer
                                        forceActiveFocus()
                                    }
                                }

                                Connections {
                                    target: root
                                    function onInputBufferChanged() {
                                        if (authInput.text !== root.inputBuffer) {
                                            authInput.text = root.inputBuffer
                                        }
                                    }
                                }

                                Connections {
                                    target: pam
                                    function onResponseRequiredChanged() {
                                        if (pam.responseRequired) {
                                            authInput.forceActiveFocus()
                                        }
                                    }
                                }
                            }

                            // Waiting / MFA polling indicator when PAM is waiting externally
                            Text {
                                visible: pam.active && !pam.responseRequired && !root.busy && root.infoText.length > 0
                                Layout.alignment: Qt.AlignHCenter
                                text: "Waiting for confirmation..."
                                font.family: root.fontFamily
                                font.pixelSize: 12
                                color: root.colFoam
                            }

                            // Error banner
                            Text {
                                visible: root.errorText.length > 0
                                Layout.fillWidth: true
                                text: root.errorText
                                font.family: root.fontFamily
                                font.pixelSize: 13
                                font.bold: true
                                color: root.colLove
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                            }

                            // Restart sign-in link
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Restart sign-in (Ctrl+R)"
                                font.family: root.fontFamily
                                font.pixelSize: 11
                                color: retryMouse.containsMouse ? root.colRose : root.colMuted

                                MouseArea {
                                    id: retryMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.restartAuth()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
