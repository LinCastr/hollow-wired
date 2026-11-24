import QtQuick
import QtQuick.Layouts
import "."

// Linha clicável dentro de um popup (sidebar/top bar/launcher/control center),
// com confirmação opcional em dois cliques, estado selecionado e feedback tátil.
Rectangle {
    id: act
    property string icon: ""
    property string label: ""
    property string detail: ""
    property bool needsConfirm: false
    property bool selected: false
    property bool armed: false
    signal activated()

    Layout.fillWidth: true
    implicitWidth: actRow.implicitWidth + 20
    implicitHeight: 34
    radius: ShellCustomization.controlRadius
    color: armed ? Theme.withAlpha(Theme.critical, 0.55)
        : actArea.pressed ? Theme.withAlpha(Theme.primary, 0.26)
        : actArea.containsMouse ? Theme.tileHigh
        : selected ? Theme.withAlpha(Theme.primary, 0.2) : Theme.tile
    border.width: ShellCustomization.isPop ? 1.5 : 1
    border.color: armed ? Theme.critical
        : actArea.containsMouse ? Theme.withAlpha(Theme.primary, 0.5)
        : selected ? Theme.withAlpha(Theme.primary, 0.4) : Theme.withAlpha(Theme.outline, 0.14)
    scale: actArea.pressed ? ShellCustomization.pressScale : 1

    Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
    Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }
    Behavior on scale { NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic } }

    Timer { id: actDisarm; interval: 3000; onTriggered: act.armed = false }

    RowLayout {
        id: actRow
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 8
        Text {
            visible: act.icon !== "" || act.armed
            text: act.armed ? Theme.icons.confirm : act.icon
            font.family: Theme.iconFontFamily
            font.pixelSize: 16
            color: act.selected || actArea.containsMouse ? Theme.primary : Theme.subtext
            Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        }
        Text {
            Layout.fillWidth: true
            text: act.armed ? Theme.t("common.click_again", "Clique de novo para confirmar") : act.label
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: act.selected || actArea.containsMouse ? Font.DemiBold : Font.Normal
            color: Theme.textColor
        }
        Text {
            visible: act.detail !== "" && !act.armed
            text: act.detail
            font.family: Theme.fontFamily
            font.pixelSize: 11
            color: actArea.containsMouse ? Theme.textColor : Theme.subtext
            Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        }
    }
    MouseArea {
        id: actArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (!act.needsConfirm || act.armed) {
                actDisarm.stop();
                act.armed = false;
                act.activated();
            } else {
                act.armed = true;
                actDisarm.restart();
            }
        }
    }
}
