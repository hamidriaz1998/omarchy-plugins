import QtQuick
import qs.Commons
import qs.Ui

BarIndicator {
  // Spider Verse: inactive icons were drawn at 45% and vanished on this bar.
  onOpacityChanged: if (Math.abs(opacity - 0.45) < 0.001) opacity = 0.9

  id: root

  readonly property var notificationService: bar?.shell?.firstPartyServiceFor("omarchy.notifications")
  readonly property bool dnd: notificationService ? notificationService.doNotDisturb : false

  active: dnd
  activeText: "󰂛"
  inactiveText: "󰂛"
  activeTooltipText: I18n.t("bar.allowNotifications")
  inactiveTooltipText: I18n.t("bar.silenceNotifications")

  onPressed: function() {
    if (root.notificationService) {
      root.notificationService.setDoNotDisturb(!root.notificationService.doNotDisturb)
    }
  }
}
