import QtQuick
import QtQuick.Controls as C

Flickable {
  id: pane
  property bool reduced: false
  property real step: 66
  property bool longList: false
  property color ink: "gray"
  readonly property real limit: Math.max(0, contentHeight - height)
  property real speed: 0
  property double stamp: 0
  property bool nativeMomentum: false
  clip: true
  contentWidth: width
  boundsBehavior: Flickable.StopAtBounds
  flickableDirection: Flickable.VerticalFlick
  flickDeceleration: reduced ? 100000 : (longList ? 1050 : 1450)
  maximumFlickVelocity: 5600

  function halt() {
    coast.stop()
    release.stop()
    cancelFlick()
    speed = 0
    stamp = 0
    nativeMomentum = false
  }
  function jump(y) {
    halt()
    contentY = Math.max(0, Math.min(limit, y))
  }
  function glide(y, ms) {
    coast.stop()
    const end = Math.max(0, Math.min(limit, y))
    if (reduced || Math.abs(end - contentY) < 1) { contentY = end; return }
    coast.from = contentY
    coast.to = end
    coast.duration = ms
    coast.start()
  }
  function finish() {
    release.stop()
    const magnitude = Math.abs(speed)
    if (!nativeMomentum && !reduced && magnitude > 0.12 && Date.now() - stamp < 110) {
      const gain = Math.min(1, (magnitude - 0.12) / 1.3)
      const ms = 210 + gain * (longList ? 860 : 560)
      const travel = speed * ms / 3 * (longList ? 1.4 : 1.1)
      glide(contentY + travel, Math.round(ms))
    }
    speed = 0
    stamp = 0
  }
  function scroll(pixels, angle, phase, now) {
    if (phase === Qt.ScrollBegin) halt()
    if (phase === Qt.ScrollEnd) { finish(); nativeMomentum = false; return }
    if (phase === Qt.NoScrollPhase) nativeMomentum = false
    if (!pixels && !angle) return
    if (flicking) cancelFlick()
    // Respect compositor momentum. For raw finger deltas, estimate release
    // velocity over several events and coast only after the fingers lift.
    if (phase === Qt.ScrollMomentum) nativeMomentum = true
    if (pixels || phase === Qt.ScrollUpdate || nativeMomentum) {
      coast.stop()
      const dy = pixels || angle * step / 120
      const dt = now - stamp
      if (dt > 80 || speed * dy < 0) speed = 0
      const v = dy / (dt > 0 && dt < 80 ? Math.max(6, dt) : 16)
      // Keep the impulse through small trailing deltas at finger lift.
      const blended = speed * 0.52 + v * 0.48
      const retained = speed * Math.exp(-Math.max(4, dt) / 76)
      speed = Math.max(-5, Math.min(5, Math.abs(blended) > Math.abs(retained) ? blended : retained))
      stamp = now
      contentY = Math.max(0, Math.min(limit, contentY + dy))
      if (!contentY || contentY === limit) speed = 0
      if (!nativeMomentum && !reduced) release.restart()
      else release.stop()
      if (reduced) speed = 0
    } else {
      // Only accumulate unspent distance in the same direction.
      release.stop()
      speed = 0
      stamp = 0
      const dy = angle * step / 120
      const left = coast.running ? coast.to - contentY : 0
      const carry = left * dy > 0 ? Math.sign(left) * Math.min((longList ? 10 : 6) * step, Math.abs(left) * 1.22) : 0
      glide(contentY + carry + dy, (longList ? 410 : 325) + Math.round(Math.min(300, Math.abs(carry) * 0.6)))
    }
  }
  onDraggingChanged: if (dragging) { coast.stop(); release.stop(); speed = 0 }
  onLimitChanged: if (contentY > limit || (coast.running && coast.to > limit)) jump(limit)
  onVisibleChanged: if (!visible) halt()
  onReducedChanged: if (reduced) halt()
  NumberAnimation { id: coast; target: pane; property: "contentY"; easing.type: Easing.OutCubic }
  Timer { id: release; interval: 46; onTriggered: pane.finish() }
  MouseArea {
    parent: pane
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    scrollGestureEnabled: true
    onWheel: e => {
      e.accepted = true
      pane.scroll(-e.pixelDelta.y, -e.angleDelta.y, e.phase, Date.now())
    }
  }
  C.ScrollBar.vertical: C.ScrollBar {
    id: rail
    policy: pane.limit > 0 ? C.ScrollBar.AlwaysOn : C.ScrollBar.AlwaysOff
    width: 9
    padding: 2
    minimumSize: 0.08
    onPressedChanged: if (pressed) pane.halt()
    background: Item {}
    contentItem: Rectangle {
      radius: 3
      color: pane.ink
      opacity: rail.hovered || rail.pressed ? 0.85 : 0.32
    }
  }
}
