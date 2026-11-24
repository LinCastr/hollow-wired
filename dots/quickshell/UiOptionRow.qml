import QtQuick
import QtQuick.Layouts
import "."

// Linha de opção alinhada (título + descrição à esquerda, controle à direita)
// com hover suave e suporte opcional a clique na linha inteira.
Rectangle {
    id: row

    property string title: ""
    property string desc: ""
    property string icon: ""
    property bool clickable: false
    property bool highlighted: false
    default property alias control: slot.data
    signal clicked()

    Layout.fillWidth: true
    implicitHeight: Math.max(46, inner.implicitHeight + 18)
    radius: ShellCustomization.controlRadius
    color: row.highlighted
        ? Theme.withAlpha(Theme.primary, 0.16)
        : (row.clickable && area.pressed
           ? Theme.withAlpha(Theme.primary, 0.14)
           : (area.containsMouse ? Theme.withAlpha(Theme.tileHigh, 0.72) : "transparent"))
    border.width: row.highlighted || area.containsMouse ? 1 : 0
    border.color: row.highlighted ? Theme.primary : Theme.withAlpha(Theme.outline, 0.25)

    Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
    Behavior on border.color { ColorAnimation { duration: Theme.ms(110) } }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (row.clickable) row.clicked()
    }

    RowLayout {
        id: inner
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        anchors.topMargin: 9
        anchors.bottomMargin: 9
        spacing: 12

        Text {
            visible: row.icon !== ""
            text: row.icon
            font.family: Theme.iconFontFamily
            font.pixelSize: 17
            color: area.containsMouse || row.highlighted ? Theme.primary : Theme.subtext
            Layout.alignment: Qt.AlignVCenter
            Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2
            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignLeft
                text: row.title
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.Medium
                color: Theme.textColor
            }
            Text {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignLeft
                visible: row.desc !== ""
                text: row.desc
                wrapMode: Text.WordWrap
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.subtext
            }
        }

        RowLayout {
            id: slot
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
            spacing: 8
        }
    }
}
