import QtQuick
import QtQuick.Layouts
import "."

// Menu de contexto (clique direito) do Gerenciador de Tarefas. Cobre a área do
// pai: clicar fora ou apertar Esc fecha. Itens:
//   { id, label }                       ação
//   { id, label, checked: true }        com marca
//   { label, enabled: false }           desabilitado
//   { header: "Texto" }                 título de grupo
//   { sep: true }                       separador
//   { id, label, danger: true }         destaque de ação destrutiva
Item {
    id: menu

    property var items: []
    property bool shown: false
    property real px: 0
    property real py: 0
    signal chosen(string id)

    visible: menu.shown || box.opacity > 0
    anchors.fill: parent
    z: 100

    function openAt(x, y, list) {
        menu.items = list;
        menu.px = x;
        menu.py = y;
        menu.shown = true;
        menu.forceActiveFocus();
    }
    function close() { menu.shown = false; }

    Keys.onEscapePressed: menu.close()

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: menu.close()
    }

    Rectangle {
        id: box
        width: 260
        height: col.implicitHeight + 12
        x: Math.max(8, Math.min(menu.width - width - 8, menu.px))
        y: Math.max(8, Math.min(menu.height - height - 8, menu.py))
        radius: Theme.radius
        color: Theme.background
        border.width: 1
        border.color: Theme.withAlpha(Theme.outline, 0.45)
        opacity: menu.shown ? 1 : 0
        scale: menu.shown ? 1 : 0.96
        transformOrigin: Item.TopLeft
        Behavior on opacity { NumberAnimation { duration: Theme.ms(120) } }
        Behavior on scale { NumberAnimation { duration: Theme.ms(140); easing.type: Easing.OutCubic } }

        // Absorve cliques em separadores, cabeçalhos e itens desabilitados
        // para não vazar para o backdrop e fechar o menu por engano.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        }

        Column {
            id: col
            x: 6
            y: 6
            width: parent.width - 12
            spacing: 2

            Repeater {
                model: menu.items
                delegate: Item {
                    id: it
                    required property var modelData
                    readonly property bool sep: !!modelData.sep
                    readonly property bool head: modelData.header !== undefined
                    readonly property bool live: !sep && !head && modelData.enabled !== false
                    width: col.width
                    height: sep ? 9 : (head ? 24 : 34)

                    Rectangle {
                        visible: it.sep
                        anchors.verticalCenter: parent.verticalCenter
                        x: 8; width: parent.width - 16; height: 1
                        color: Theme.withAlpha(Theme.subtext, 0.2)
                    }
                    Text {
                        visible: it.head
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 3
                        text: it.head ? it.modelData.header : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Theme.subtext
                    }
                    Rectangle {
                        visible: it.live || (!it.sep && !it.head)
                        anchors.fill: parent
                        radius: Math.max(6, Theme.radius - 4)
                        color: !it.live ? "transparent"
                             : (area.pressed
                                ? Theme.withAlpha(it.modelData.danger ? Theme.critical : Theme.primary, 0.32)
                                : (area.containsMouse
                                   ? Theme.withAlpha(it.modelData.danger ? Theme.critical : Theme.primary, 0.2)
                                   : "transparent"))
                        scale: it.live && area.pressed ? 0.98 : 1
                        Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                        Behavior on scale { NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic } }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !!it.modelData.checked
                            text: Theme.icons.check
                            font.family: Theme.iconFontFamily
                            font.pixelSize: 14
                            color: Theme.primary
                        }
                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 32
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: it.modelData.label || ""
                            elide: Text.ElideRight
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: !it.live ? Theme.withAlpha(Theme.subtext, 0.5)
                                 : (it.modelData.danger && area.containsMouse ? Theme.critical : Theme.textColor)
                            Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: it.live
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const id = it.modelData.id;
                                menu.close();
                                menu.chosen(id);
                            }
                        }
                    }
                }
            }
        }
    }
}
