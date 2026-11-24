import QtQuick
import "."

// Switch tátil animado com hover claro, thumb expansível ao pressionar e
// adaptação automática ao estilo visual (modern / wired / pop).
Rectangle {
    id: sw
    property bool checked: false
    property bool enabledToggle: true
    signal toggled(bool value)

    implicitWidth: 44
    implicitHeight: 24
    radius: ShellCustomization.isWired ? 6 : 12
    opacity: enabledToggle ? 1 : 0.4
    color: sw.checked
        ? (area.containsMouse ? Theme.mix(Theme.primary, Theme.foreground, 0.1) : Theme.primary)
        : (area.containsMouse ? Theme.withAlpha(Theme.subtext, 0.42) : Theme.withAlpha(Theme.subtext, 0.26))
    border.width: ShellCustomization.cardBorderW
    border.color: sw.checked
        ? Theme.primary
        : (area.containsMouse ? Theme.withAlpha(Theme.primary, 0.5) : Theme.withAlpha(Theme.outline, 0.35))
    scale: area.pressed && enabledToggle ? 0.94 : 1

    Behavior on color { ColorAnimation { duration: Theme.ms(130) } }
    Behavior on border.color { ColorAnimation { duration: Theme.ms(130) } }
    Behavior on scale { NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic } }

    Rectangle {
        id: knob
        width: area.pressed ? 21 : 18
        height: 18
        radius: ShellCustomization.isWired ? 4 : 9
        anchors.verticalCenter: parent.verticalCenter
        x: sw.checked ? parent.width - width - 3 : 3
        color: sw.checked ? Theme.background : Theme.textColor
        Behavior on x {
            NumberAnimation {
                duration: Theme.ms(145)
                easing.type: ShellCustomization.isPop ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: 1.15
            }
        }
        Behavior on width { NumberAnimation { duration: Theme.ms(90) } }
        Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: sw.enabledToggle
        cursorShape: Qt.PointingHandCursor
        onClicked: sw.toggled(!sw.checked)
    }
}
