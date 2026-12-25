import QtQuick
import qs.Commons
import qs.Ui

BarIndicator {
  // Spider Verse: inactive icons were drawn at 45% and vanished on this bar.
  onOpacityChanged: if (Math.abs(opacity - 0.45) < 0.001) opacity = 0.9

  id: root

  readonly property var idleService: bar?.shell?.firstPartyServiceFor("omarchy.idle")

  active: idleService ? idleService.stayAwake : false
  // A mug without a saucer, which drew a line under the cup.
  activeText: ""
  inactiveText: ""
  activeTooltipText: I18n.t("bar.allowIdleLock")
  inactiveTooltipText: I18n.t("bar.stayAwake")

  function toggle() {
    if (root.idleService) root.idleService.setIdleEnabled(root.active)
  }

  onPressed: function() { root.toggle() }
}
