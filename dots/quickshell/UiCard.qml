import QtQuick
import QtQuick.Layouts
import "."

// Cartão/superfície reutilizável que segue automaticamente o estilo escolhido
// em ShellCustomization.uiStyle:
//   - "modern": arredondado suave (DarkShadow/Serpentinum), borda sutil
//   - "wired":  técnico, cantos mais retos, borda precisa
//   - "pop":    tátil 2.5D (inspirado no SekaiPop), borda marcada + sombra dura
Item {
    id: root

    property color fillColor: Theme.withAlpha(Theme.tile, 0.78)
    property color hoverFillColor: Theme.tileHigh
    property color borderColor: ShellCustomization.isPop
        ? Theme.withAlpha(Theme.primary, 0.55)
        : Theme.withAlpha(Theme.outline, 0.28)
    property color hoverBorderColor: Theme.withAlpha(Theme.primary, 0.55)
    property int cardRadius: ShellCustomization.cardRadius
    property int padding: 14
    property bool interactive: false
    property bool hovered: false
    property bool pressed: false
    property bool highlighted: false
    default property alias content: body.data

    implicitWidth: body.implicitWidth + padding * 2
    implicitHeight: body.implicitHeight + padding * 2

    // Sombra dura deslocada no estilo Tátil-Pop (afunda ao pressionar)
    Rectangle {
        visible: ShellCustomization.isPop
        x: root.pressed ? 1 : 3
        y: root.pressed ? 1 : 3
        width: parent.width
        height: parent.height
        radius: root.cardRadius
        color: Theme.withAlpha(Theme.background, 0.85)
        border.width: 1
        border.color: Theme.withAlpha(Theme.primary, 0.35)
        Behavior on x { NumberAnimation { duration: Theme.ms(80) } }
        Behavior on y { NumberAnimation { duration: Theme.ms(80) } }
    }

    Rectangle {
        id: surface
        x: ShellCustomization.isPop && root.pressed ? 2 : 0
        y: ShellCustomization.isPop && root.pressed ? 2 : 0
        width: parent.width
        height: parent.height
        radius: root.cardRadius
        color: root.highlighted
            ? Theme.withAlpha(Theme.primary, 0.14)
            : (root.interactive && root.hovered ? root.hoverFillColor : root.fillColor)
        border.width: root.highlighted ? Math.max(ShellCustomization.cardBorderW, 1.5) : ShellCustomization.cardBorderW
        border.color: root.highlighted
            ? Theme.primary
            : (root.interactive && root.hovered ? root.hoverBorderColor : root.borderColor)
        scale: !ShellCustomization.isPop && root.interactive && root.pressed ? ShellCustomization.pressScale : 1

        Behavior on color { ColorAnimation { duration: Theme.ms(115) } }
        Behavior on border.color { ColorAnimation { duration: Theme.ms(115) } }
        Behavior on scale { NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic } }
        Behavior on x { NumberAnimation { duration: Theme.ms(80) } }
        Behavior on y { NumberAnimation { duration: Theme.ms(80) } }

        ColumnLayout {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root.padding
            spacing: 0
        }
    }
}
