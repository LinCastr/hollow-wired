import QtQuick
import QtQuick.Layouts
import "."

// Slider horizontal (0-1) com ícone clicável à esquerda e % à direita.
// `moved(v)` dispara enquanto arrasta/clica/rola; `value` é só exibição
// (quem usa amarra no valor real, ex.: volume do PipeWire ou brilho).
RowLayout {
    id: root
    property real value: 0
    // Teto do slider (1 = 100%). Volume de saída usa AudioPrefs.maxVolume (até 1.5).
    property real max: 1
    property string icon: ""
    property string label: ""
    property bool dimmed: false
    readonly property bool dragging: area.pressed
    signal moved(real v)
    signal iconClicked()

    // Mantém valor local enquanto o usuário arrasta/rola e por um curto tempo
    // depois, evitando que o slider "pule de volta" antes do backend aplicar.
    property real localValue: -1
    readonly property real shown: localValue >= 0 ? localValue : Math.max(0, Math.min(root.max, value))
    readonly property real ratio: Math.max(0, Math.min(1, root.shown / Math.max(0.001, root.max)))
    property real wheelAcc: 0

    function setLocal(v) {
        localValue = Math.max(0, Math.min(root.max, v));
        settleTimer.restart();
        moved(localValue);
    }
    function wheelStep(dy) {
        wheelAcc += dy;
        const steps = Math.trunc(wheelAcc / 120);
        if (steps === 0) return;
        wheelAcc -= steps * 120;
        setLocal(Math.round((shown + steps * 0.05) * 20) / 20);
    }
    Timer {
        id: settleTimer
        interval: 1400
        onTriggered: if (!area.pressed) { root.localValue = -1; root.wheelAcc = 0; }
    }

    Layout.fillWidth: true
    spacing: 10

    Rectangle {
        id: iconBtn
        implicitWidth: 32
        implicitHeight: 32
        radius: 16
        color: iconArea.pressed ? Theme.withAlpha(Theme.primary, 0.25)
             : (iconArea.containsMouse ? Theme.tileHigh : "transparent")
        scale: iconArea.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        Behavior on scale { NumberAnimation { duration: Theme.ms(100); easing.type: Easing.OutCubic } }

        Text {
            anchors.centerIn: parent
            text: root.icon
            font.family: Theme.iconFontFamily
            font.pixelSize: 18
            color: root.dimmed ? Theme.subtext : Theme.primary
            Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
        }
        MouseArea {
            id: iconArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.iconClicked()
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        Text {
            visible: root.label !== ""
            Layout.fillWidth: true
            text: root.label
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: 11
            color: area.containsMouse || area.pressed ? Theme.textColor : Theme.subtext
            Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
        }
        Item {
            id: track
            Layout.fillWidth: true
            implicitHeight: 20
            implicitWidth: 180

            // Trilho de fundo (engrossa levemente no hover/arraste)
            Rectangle {
                id: trackBg
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: area.pressed || area.containsMouse ? 8 : 6
                radius: height / 2
                color: area.containsMouse || area.pressed
                       ? Theme.withAlpha(Theme.primary, 0.28)
                       : Theme.withAlpha(Theme.primary, 0.18)
                Behavior on height { NumberAnimation { duration: Theme.ms(110); easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.ms(110) } }

                Rectangle {
                    width: Math.max(height, parent.width * root.ratio)
                    height: parent.height
                    radius: parent.radius
                    color: root.dimmed ? Theme.subtext : Theme.primary
                    Behavior on color { ColorAnimation { duration: Theme.ms(120) } }
                    Behavior on width {
                        enabled: !area.pressed
                        NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic }
                    }
                }
            }

            // Halo suave ao passar o mouse ou arrastar
            Rectangle {
                x: thumb.x + thumb.width / 2 - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: area.pressed ? 26 : (area.containsMouse ? 22 : 0)
                height: width
                radius: width / 2
                color: Theme.withAlpha(root.dimmed ? Theme.subtext : Theme.primary, area.pressed ? 0.26 : 0.16)
                Behavior on width { NumberAnimation { duration: Theme.ms(120); easing.type: Easing.OutCubic } }
            }

            // Thumb principal
            Rectangle {
                id: thumb
                x: (track.width - width) * root.ratio
                anchors.verticalCenter: parent.verticalCenter
                width: area.pressed ? 17 : (area.containsMouse ? 15 : 12)
                height: width
                radius: width / 2
                color: Theme.textColor
                border.width: area.pressed || area.containsMouse ? 2 : 0
                border.color: root.dimmed ? Theme.subtext : Theme.primary
                Behavior on width { NumberAnimation { duration: Theme.ms(100); easing.type: Easing.OutCubic } }
                Behavior on x {
                    enabled: !area.pressed
                    NumberAnimation { duration: Theme.ms(90); easing.type: Easing.OutCubic }
                }
            }

            MouseArea {
                id: area
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                function set(mx) {
                    const w = Math.max(1, track.width);
                    root.setLocal(((mx - 4) / w) * root.max);
                }
                onPressed: mouse => set(mouse.x)
                onPositionChanged: mouse => { if (pressed) set(mouse.x); }
                onReleased: settleTimer.restart()
                onWheel: wheel => root.wheelStep(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x)
            }
        }
    }

    Text {
        Layout.preferredWidth: 36
        horizontalAlignment: Text.AlignRight
        text: Math.round(root.shown * 100) + "%"
        font.family: Theme.fontFamily
        font.pixelSize: 11
        font.weight: area.pressed || area.containsMouse ? Font.Medium : Font.Normal
        color: area.pressed || area.containsMouse ? Theme.textColor : Theme.subtext
        Behavior on color { ColorAnimation { duration: Theme.ms(110) } }
    }
}
