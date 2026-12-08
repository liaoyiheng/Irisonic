import QtQuick

FrameAnimation {
    id: clock

    property real positionMs: 0
    readonly property real smoothPositionMs: positionMs + leadMs
    property real leadMs: 0
    property real lastSyncWallMs: 0

    function resync() {
        lastSyncWallMs = Date.now()
        leadMs = 0
    }

    onPositionMsChanged: resync()
    onRunningChanged: resync()
    onTriggered: leadMs = Math.max(0, Math.min(120, Date.now() - lastSyncWallMs))
}
