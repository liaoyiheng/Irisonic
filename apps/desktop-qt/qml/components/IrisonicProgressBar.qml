import QtQuick
import QtQuick.Controls.Basic
import Irisonic

ProgressBar {
    id: root

    background: Rectangle {
        implicitWidth: 200
        implicitHeight: 6
        radius: height / 2
        color: Theme.tertiarySurface
    }

    contentItem: Item {
        id: track
        property real sweepPosition: 0
        clip: true

        Rectangle {
            visible: width > 0
            width: track.width * (root.indeterminate ? 0.3 : root.position)
            height: track.height
            x: root.indeterminate ? (track.width + width) * track.sweepPosition - width
                                  : (root.mirrored ? track.width - width : 0)
            radius: height / 2
            color: Theme.accent
        }

        NumberAnimation on sweepPosition {
            from: root.mirrored ? 1 : 0
            to: root.mirrored ? 0 : 1
            duration: Motion.dur(1200)
            loops: Animation.Infinite
            running: root.visible && root.indeterminate
        }
    }
}
