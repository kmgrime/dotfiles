pragma Singleton

import QtQuick

QtObject {
    // Rose Pine Main palette (https://rosepinetheme.com/palette)
    readonly property color base:          "#191724"
    readonly property color surface:       "#1f1d2e"
    readonly property color overlay:       "#26233a"
    readonly property color muted:         "#6e6a86"
    readonly property color subtle:        "#908caa"
    readonly property color text:          "#e0def4"
    readonly property color love:          "#eb6f92"
    readonly property color gold:          "#f6c177"
    readonly property color rose:          "#ebbcba"
    readonly property color pine:          "#31748f"
    readonly property color foam:          "#9ccfd8"
    readonly property color iris:          "#c4a7e7"
    readonly property color highlightLow:  "#21202e"
    readonly property color highlightMed:  "#403d52"
    readonly property color highlightHigh: "#524f67"

    // Surfaces
    readonly property color barBg:         Qt.alpha(base, 0.65)
    readonly property color barHover:      Qt.alpha(overlay, 0.72)
    readonly property color barActive:     Qt.alpha(overlay, 0.90)
    readonly property color popupBg:       Qt.alpha(base, 0.92)
    readonly property color popupBorder:   Qt.alpha(highlightMed, 0.90)
    readonly property color itemHover:     Qt.alpha(overlay, 0.85)

    // Typography & metrics
    readonly property string fontFamily:   "JetBrainsMono Nerd Font"
    readonly property int fontSize:        12
    readonly property int fontSizeSmall:   11
    readonly property int iconSize:        14
    readonly property int barHeight:       28
    readonly property int radius:          12
    readonly property int pillRadius:      6
}
