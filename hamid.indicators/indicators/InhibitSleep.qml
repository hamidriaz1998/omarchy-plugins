import QtQuick
import qs.Ui

BarIndicator {
  // Spider Verse: inactive icons were drawn at 45% and vanished on this bar.
  onOpacityChanged: if (Math.abs(opacity - 0.45) < 0.001) opacity = 0.9

  id: root

  // State lives on the widget root (indicatorHost): this QML is instantiated
  // once per block (inactive + active) and must not own the Process itself.
  active: indicatorHost ? indicatorHost.inhibitSleepActive === true : false
  activeText: "󰒲"
  inactiveText: "󰒲"
  activeTooltipText: "Lid / Sleep / Idle inhibited"
  inactiveTooltipText: "Inhibit sleep"

  onPressed: function() {
    if (root.indicatorHost && root.indicatorHost.toggleInhibitSleep)
      root.indicatorHost.toggleInhibitSleep()
  }
}
