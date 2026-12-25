import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Ui

BarIndicator {
  // Spider Verse: inactive icons were drawn at 45% and vanished on this bar.
  onOpacityChanged: if (Math.abs(opacity - 0.45) < 0.001) opacity = 0.9

  id: root

  // Only the inactive delegate observes capture changes. Both copies read
  // the same result, so revealing the active icon never starts a second probe.
  readonly property bool observer: indicatorBlock === "inactive" && !!indicatorHost
  readonly property string backend: backendFile.text.trim()
  readonly property string captureIds: {
    if (!observer || !Pipewire.nodes) return ""
    var ids = []
    var nodes = Pipewire.nodes.values
    for (var i = 0; i < nodes.length; ++i) {
      var node = nodes[i]
      if (node && node.isStream && !node.isSink) ids.push(node.id)
    }
    return ids.join(",")
  }

  WatchedFile {
    id: backendFile
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/defaults/dictation"
  }

  active: !!indicatorHost && indicatorHost.dictating
  activeText: "󰍬"
  inactiveText: "󰍬"
  activeTooltipText: "Dictation recording"
  inactiveTooltipText: "Dictation settings"

  onCaptureIdsChanged: settle.restart()
  onBackendChanged: if (observer) settle.restart()
  onObserverChanged: if (observer) settle.restart()

  Timer {
    id: settle
    interval: 150
    onTriggered: {
      if (!root.observer) return
      if (statusProc.running) { restart(); return }
      if (!root.captureIds || (root.backend !== "hex" && root.backend !== "voxtype")) {
        root.indicatorHost.dictating = false
        return
      }
      statusProc.command = root.backend === "hex" ? ["hex", "status", "--json"] : ["voxtype", "status"]
      statusProc.running = true
    }
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (!root.observer) return
        var recording = false
        if (root.backend === "hex") {
          try { recording = JSON.parse(text).capture.recording === "dictation" } catch (e) {}
        } else if (root.backend === "voxtype") {
          recording = text.trim() === "recording"
        }
        root.indicatorHost.dictating = recording
      }
    }
  }

  onPressed: function() {
    if (!root.bar) return
    root.bar.run(backend === "hex" ? "hex app" : backend === "voxtype"
      ? "omarchy-voxtype-config" : "omarchy-menu summon setup.default.dictation")
  }
}
