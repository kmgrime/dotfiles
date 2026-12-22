pragma Singleton

import QtQuick

QtObject {
    // Neutral monochrome palette (black, white, and grey)
    readonly property color base:          "#0c0c0c"
    readonly property color surface:       "#161616"
    readonly property color overlay:       "#282828"
    readonly property color muted:         "#666666"
    readonly property color subtle:        "#9a9a9a"
    readonly property color text:          "#f0f0f0"
    readonly property color love:          "#d4d4d4"
    readonly property color gold:          "#b8b8b8"
    readonly property color rose:          "#ffffff"
    readonly property color pine:          "#a8a8a8"
    readonly property color foam:          "#e4e4e4"
    readonly property color iris:          "#c8c8c8"
    readonly property color highlightLow:  "#1c1c1c"
    readonly property color highlightMed:  "#383838"
    readonly property color highlightHigh: "#525252"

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
