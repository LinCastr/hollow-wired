import QtQuick
import QtQuick.Layouts
import "."

// Botão tátil padrão do rice. Responde ao ShellCustomization.uiStyle
// (modern / wired / pop) com hover nítido e afundada física ao clicar.
Item {
    id: btn

    property string text: ""
    property string icon: ""
    property string variant: "secondary" // secondary | primary | ghost | danger
    property bool active: false
    property bool enabledBtn: true
    property int hPad: 14
    property int vPad: 7
    property int fontSize: 12
    property int iconSize: 15
    signal clicked()

    implicitWidth: Math.max(32, row.implicitWidth + hPad * 2)
    implicitHeight: Math.max(32, row.implicitHeight + vPad * 2)
    opacity: btn.enabledBtn ? 1 : 0.42

    readonly property bool isPrimary: variant === "primary" || active
    readonly property bool isDanger: variant === "danger"
    readonly property bool isGhost: variant === "ghost"

    // Sombra dura 2.5D no estilo Tátil-Pop
    Rectangle {
        visible: ShellCustomization.isPop && !btn.isGhost
        x: area.pressed ? 0 : 2
        y: area.pressed ? 0 : 2
        width: parent.width
        height: parent.height
        radius: ShellCustomization.controlRadius
        color: Theme.withAlpha(Theme.background, 0.85)
        border.width: 1
        border.color: btn.isDanger ? Theme.withAlpha(Theme.critical, 0.5) : Theme.withAlpha(Theme.primary, 0.4)
        Behavior on x { NumberAnimation { duration: Theme.ms(70) } }
        Behavior on y { NumberAnimation { duration: Theme.ms(70) } }
    }

    Rectangle {
        id: bg
        x: ShellCustomization.isPop && area.pressed ? 2 : 0
        y: ShellCustomization.isPop && area.pressed ? 2 : 0
        width: parent.width
        height: parent.height
        radius: ShellCustomization.controlRadius
        color: {
            if (btn.isDanger) {
                return area.pressed ? Theme.critical
                     : (area.containsMouse ? Theme.withAlpha(Theme.critical, 0.28) : Theme.withAlpha(Theme.critical, 0.16));
            }
            if (btn.isPrimary) {
                return area.pressed ? Theme.mix(Theme.primary, Theme.background, 0.15)
                     : (area.containsMouse ? Theme.mix(Theme.primary, Theme.foreground, 0.12) : Theme.primary);
            }
            if (btn.isGhost) {
                return area.pressed ? Theme.withAlpha(Theme.primary, 0.2)
                     : (area.containsMouse ? Theme.tileHigh : "transparent");
            }
            return area.pressed ? Theme.withAlpha(Theme.primary, 0.2)
                 : (area.containsMouse ? Theme.tileHigh : Theme.tile);
        }
        border.width: btn.isGhost && !area.containsMouse ? 0 : ShellCustomization.cardBorderW
        border.color: {
            if (btn.isDanger) return Theme.withAlpha(Theme.critical, area.containsMouse ? 0.85 : 0.45);
            if (btn.isPrimary) return Theme.primary;
            return area.containsMouse ? Theme.withAlpha(Theme.primary, 0.55) : Theme.withAlpha(Theme.outline, 0.28);
        }
        scale: !ShellCustomization.isPop && area.pressed && btn.enabledBtn ? ShellCustomization.pressScale : 1

        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.ms(95)
                easing.type: ShellCustomization.isPop ? Easing.OutBack : Easing.OutCubic
            }
        }
        Behavior on x { NumberAnimation { duration: Theme.ms(70) } }
        Behavior on y { NumberAnimation { duration: Theme.ms(70) } }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: btn.icon !== "" && btn.text !== "" ? 7 : 0

            Text {
                visible: btn.icon !== ""
                text: btn.icon
                font.family: Theme.iconFontFamily
                font.pixelSize: btn.iconSize
                color: {
                    if (btn.isDanger) return area.pressed ? Theme.background : Theme.critical;
                    if (btn.isPrimary) return Theme.background;
                    return area.containsMouse ? Theme.primary : Theme.subtext;
                }
                Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
            }
            Text {
                visible: btn.text !== ""
                text: btn.text
                font.family: Theme.fontFamily
                font.pixelSize: btn.fontSize
                font.weight: btn.isPrimary ? Font.DemiBold : Font.Medium
                color: {
                    if (btn.isDanger) return area.pressed ? Theme.background : Theme.critical;
                    if (btn.isPrimary) return Theme.background;
                    return Theme.textColor;
                }
                Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: btn.enabledBtn
        cursorShape: btn.enabledBtn ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: btn.clicked()
    }
}
