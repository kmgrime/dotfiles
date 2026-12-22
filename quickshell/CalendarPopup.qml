import QtQuick
import QtQuick.Layouts
import "core"

BarPopup {
    id: root

    property date today: new Date()
    property int viewYear: today.getFullYear()
    property int viewMonth: today.getMonth() // 0-11

    popupWidth: 316
    centerAnchor: true

    onOpenChanged: {
        if (open) {
            const now = root.today || new Date()
            viewYear = now.getFullYear()
            viewMonth = now.getMonth()
        }
    }

    readonly property bool isCurrentMonth:
        viewYear === today.getFullYear() && viewMonth === today.getMonth()

    function stepMonth(delta) {
        let m = viewMonth + delta
        let y = viewYear
        while (m < 0) { m += 12; y -= 1 }
        while (m > 11) { m -= 12; y += 1 }
        viewMonth = m
        viewYear = y
    }

    function goToday() {
        viewYear = today.getFullYear()
        viewMonth = today.getMonth()
    }

    function isoWeekNumber(y, m, d) {
        const dt = new Date(Date.UTC(y, m, d))
        const dayNum = dt.getUTCDay() || 7
        dt.setUTCDate(dt.getUTCDate() + 4 - dayNum)
        const yearStart = new Date(Date.UTC(dt.getUTCFullYear(), 0, 1))
        return Math.ceil((((dt - yearStart) / 86400000) + 1) / 7)
    }

    readonly property int currentIsoWeek: isoWeekNumber(today.getFullYear(), today.getMonth(), today.getDate())

    readonly property var monthTitle: {
        const d = new Date(viewYear, viewMonth, 1)
        return Qt.formatDate(d, "MMMM yyyy")
    }

    // Build 6 weeks (Monday-first) with ISO week numbers (only while open)
    readonly property var weeks: {
        if (!root.open) return []
        const firstOfMonth = new Date(viewYear, viewMonth, 1)
        const mondayOffset = (firstOfMonth.getDay() + 6) % 7 // Mon=0 ... Sun=6
        const startDay = 1 - mondayOffset

        const ty = today.getFullYear()
        const tm = today.getMonth()
        const td = today.getDate()

        const rows = []
        for (let w = 0; w < 6; w++) {
            const days = []
            let hasToday = false
            let weekNum = 0

            for (let i = 0; i < 7; i++) {
                const cellDate = new Date(viewYear, viewMonth, startDay + w * 7 + i)
                const cy = cellDate.getFullYear()
                const cm = cellDate.getMonth()
                const cd = cellDate.getDate()
                const isToday = (cy === ty && cm === tm && cd === td)
                if (isToday) hasToday = true
                if (i === 0) weekNum = isoWeekNumber(cy, cm, cd)

                days.push({
                    day: cd,
                    inMonth: cm === viewMonth,
                    isToday: isToday,
                    isWeekend: i >= 5
                })
            }

            rows.push({
                week: weekNum,
                isCurrentWeek: hasToday,
                days: days
            })
        }
        return rows
    }

    ColumnLayout {
        width: parent.width
        spacing: 10

        // Month navigation header
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.pillRadius
                color: prevMouse.containsMouse ? Theme.itemHover : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅁"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: Theme.text
                }

                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.stepMonth(-1)
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitHeight: 26
                implicitWidth: monthLabel.implicitWidth + 14
                radius: Theme.pillRadius
                color: (!root.isCurrentMonth && titleMouse.containsMouse) ? Theme.itemHover : "transparent"

                Text {
                    id: monthLabel
                    anchors.centerIn: parent
                    text: root.monthTitle
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                    color: Theme.text
                }

                MouseArea {
                    id: titleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.isCurrentMonth ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: root.goToday()
                }
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Theme.pillRadius
                color: nextMouse.containsMouse ? Theme.itemHover : "transparent"

                Text {
                    anchors.centerIn: parent
                    text: "󰅂"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.iconSize
                    color: Theme.text
                }

                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.stepMonth(1)
                }
            }
        }

        // Weekday header + ISO week column
        RowLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.preferredWidth: 30
                horizontalAlignment: Text.AlignHCenter
                text: "Wk"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                font.bold: true
                color: Theme.muted
            }

            Rectangle {
                implicitWidth: 1
                implicitHeight: 14
                color: Theme.highlightMed
                Layout.rightMargin: 4
            }

            Repeater {
                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

                delegate: Text {
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.bold: true
                    color: index >= 5 ? Theme.iris : Theme.subtle
                }
            }
        }

        // Calendar weeks grid
        Item {
            Layout.fillWidth: true
            implicitHeight: weeksCol.implicitHeight

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: (wheel) => {
                    if (wheel.angleDelta.y > 0) root.stepMonth(-1)
                    else if (wheel.angleDelta.y < 0) root.stepMonth(1)
                }
            }

            ColumnLayout {
                id: weeksCol
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 3

                Repeater {
                    model: root.weeks

                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2

                        // ISO week number
                        Rectangle {
                            Layout.preferredWidth: 30
                            implicitHeight: 28
                            radius: Theme.pillRadius
                            color: modelData.isCurrentWeek ? Qt.alpha(Theme.overlay, 0.9) : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: modelData.week
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: modelData.isCurrentWeek
                                color: modelData.isCurrentWeek ? Theme.foam : Theme.muted
                            }
                        }

                        Rectangle {
                            implicitWidth: 1
                            implicitHeight: 18
                            color: Theme.highlightLow
                            Layout.rightMargin: 4
                        }

                        // Days Mon-Sun
                        Repeater {
                            model: modelData.days

                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: Theme.pillRadius
                                color: modelData.isToday ? Theme.rose : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.day
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.bold: modelData.isToday
                                    color: {
                                        if (modelData.isToday) return Theme.base
                                        if (!modelData.inMonth) return Theme.muted
                                        if (modelData.isWeekend) return Theme.iris
                                        return Theme.text
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Footer: current week + jump to Today when browsing another month
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2

            Text {
                text: "Week " + root.currentIsoWeek + "  •  " + Qt.formatDate(root.today, "ddd d MMM")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.subtle
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                visible: !root.isCurrentMonth
                implicitHeight: 22
                implicitWidth: todayBtnLabel.implicitWidth + 12
                radius: Theme.pillRadius
                color: todayBtnMouse.containsMouse ? Theme.itemHover : Theme.surface

                Text {
                    id: todayBtnLabel
                    anchors.centerIn: parent
                    text: "Today"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.rose
                }

                MouseArea {
                    id: todayBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.goToday()
                }
            }
        }
    }
}
