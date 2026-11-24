import QtQuick
import QtMultimedia

// Fundo de vídeo isolado do LockView para evitar carregar QtMultimedia/FFmpeg/VAAPI
// na memória do Quickshell quando o wallpaper da tela de bloqueio não for vídeo.
Video {
    id: root
    property string videoSource: ""

    anchors.fill: parent
    source: videoSource !== "" ? "file://" + videoSource : ""
    fillMode: VideoOutput.PreserveAspectCrop
    loops: MediaPlayer.Infinite
    muted: true
    autoPlay: true
    opacity: playbackState === MediaPlayer.PlayingState ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 600 } }
}
