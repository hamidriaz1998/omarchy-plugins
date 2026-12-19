import "Logs.js" as Logs
import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

BarWidget {
  id: root
  moduleName: "hamid.services"
  implicitWidth: icon.implicitWidth
  implicitHeight: icon.implicitHeight
  property bool popupOpen: false
  property var states: ({})
  property string detail: ""
  property string confirmKey: ""
  property string errorText: ""
  property string output: ""
  property string task: ""
  readonly property var names: ["docker","sshd","tailscaled","bluetooth","clipcatch","opencode","fluxd","omarchy-tailscale-receive","owed","omarchy-browser-prewarm","hex"]
  Translations { id: trn; directory: Qt.resolvedUrl("i18n") }

  function close() { services.halt(); journal.halt(); popupOpen = false; confirmKey = ""; detail = ""; output = "" }
  function request(action, name) {
    if (worker.running) return
    errorText = ""
    confirmKey = ""
    task = action
    targetName = name
    worker.command = ["/usr/bin/python", decodeURIComponent(Qt.resolvedUrl("services.py").toString().slice(7)), action, name || ""]
    worker.running = true
  }
  onPopupOpenChanged: if (popupOpen) { filter = 0; services.jump(0); request("status","") }
  Process {
    id: worker
    stdout: StdioCollector { waitForEnd: true }
    onExited: (code, status) => {
      try {
        const data = JSON.parse(stdout.text)
        if (data.states) root.states = data.states
        if (data.error) root.errorText = data.error
        if (root.detail && data.logs !== undefined) {
          root.output = data.logs
          Qt.callLater(() => journal.jump(journal.limit))
        }
      } catch (e) { root.errorText = trn.t("error") }
    }
  }
  WidgetButton {
    id: icon
    anchors.fill: parent
    bar: root.bar
    text: "󰒋"
    tooltipText: trn.t("title")
    onPressed: root.popupOpen ? root.close() : root.popupOpen = true
  }
  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  readonly property var glyphs: ["󰡨","󰆍","󰖂","󰂯","󰇚","󰅴","󰄜","󰋻","󰋩","󰖟","󰍬"]
  readonly property color ink: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  property int filter: 0
  property bool warningsOnly: false
  property string targetName: ""
  readonly property int upCount: names.filter(n => states[n] === "active").length
  readonly property bool loaded: Object.keys(states).length > 0
  readonly property var displayed: names.filter(n => !filter || (states[n] === "active") === (filter === 1))
  readonly property var logLines: Logs.parse(output)
  readonly property var issues: logLines.filter(row => row.level === "warning" || row.level === "error")
  function group(n) { const i = names.indexOf(n); return i < 4 ? "system" : i < 6 ? "apps" : "user" }
  function showLogs(n) {
    if (worker.running) return
    services.halt()
    warningsOnly = false
    output = ""
    detail = n
    request("logs",n)
  }
  function back() {
    journal.halt()
    detail = ""
    output = ""
    errorText = ""
  }
  function choose(n) {
    services.halt()
    errorText = ""
    if (states[n] === "active" || n === "sshd" || (n === "docker" && states["docker.socket"] === "active"))
      confirmKey = n
    else request("start",n)
  }
  component Action: Button {
    enabled: !worker.running
    opacity: enabled ? 1 : 0.48
    verticalPadding: Style.space(5)
    horizontalPadding: Style.space(8)
    foreground: root.ink
  }
  component Rule: Rectangle { height: 1; color: root.ink; opacity: 0.14 }
  component Pane: Momentum {
    width: parent.width
    reduced: Style.reduceMotion
    ink: root.ink
    step: Style.space(86)
    height: Math.max(Style.space(90), Math.min(Style.space(484),popup.availableCardHeight - popup.verticalContentInset - header.height - tabs.height - (feedback.visible ? feedback.height : 0) - Style.space(48)))
  }
  PopupCard {
    id: popup
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(root.detail ? 668 : 490))
    contentHeight: popup.fittedContentHeight(body.implicitHeight)
    Column {
      id: body
      width: parent.width
      spacing: Style.space(8)
      Row {
        id: header
        width: parent.width
        spacing: Style.space(6)
        Action {
          id: backButton
          visible: !!root.detail
          iconText: "󰁍"
          tooltipText: trn.t("back")
          onClicked: root.back()
        }
        Label {
          width: parent.width - refresh.width - parent.spacing - (backButton.visible ? backButton.width + parent.spacing : 0)
          anchors.verticalCenter: parent.verticalCenter
          font.bold: true
          font.pixelSize: Style.font.title
          text: root.detail ? trn.t("logTitle").arg(trn.t(root.detail)) : trn.t("title")
          elide: Text.ElideRight
        }
        Action {
          id: refresh
          iconText: "󰑐"
          iconSpinning: worker.running && !Style.reduceMotion
          text: trn.t("refresh")
          onClicked: root.request(root.detail ? "logs" : "status",root.detail)
        }
      }
      Row {
        id: tabs
        spacing: Style.space(4)
        width: parent.width
        Repeater {
          model: root.detail ? ["entries","warnings"] : ["all","active","other"]
          delegate: Action {
            required property int index
            required property string modelData
            readonly property int countValue: root.detail ? (index ? root.issues.length : root.logLines.length) :
              (index === 0 ? root.names.length : index === 1 ? root.upCount : root.names.length - root.upCount)
            selected: index === (root.detail ? Number(root.warningsOnly) : root.filter)
            text: trn.t(modelData) + "  " + (root.loaded || root.detail ? Commons.I18n.formatNumber(countValue) : "…")
            onClicked: {
              root.confirmKey = ""
              if (root.detail) {
                root.warningsOnly = !!index
                Qt.callLater(() => journal.jump(journal.limit))
              } else {
                root.filter = index
                services.jump(0)
              }
            }
          }
        }
        Item { visible: !!root.detail; width: Style.space(12); height: 1 }
        Action { id: first; visible: !!root.detail; iconText: "󰄿"; tooltipText: trn.t("first"); onClicked: journal.glide(0,248) }
        Action { id: latest; visible: !!root.detail; iconText: "󰄼"; tooltipText: trn.t("latest"); onClicked: journal.glide(journal.limit,248) }
      }
      Rule { width: parent.width }
      Pane {
        id: services
        visible: !root.detail
        contentHeight: rows.implicitHeight
        enabled: !root.confirmKey
        Column {
          id: rows
          width: services.width - Style.space(12)
          Repeater {
            model: root.displayed
            delegate: Column {
              id: entry
              required property int index
              required property string modelData
              width: rows.width
              readonly property string key: modelData
              readonly property bool up: root.states[key] === "active"
              readonly property bool socketOn: key === "docker" && !up && root.states["docker.socket"] === "active"
              readonly property bool pending: worker.running && root.targetName === key && ["start","stop"].includes(root.task)
              readonly property string result: pending ? (root.task === "start" ? "activating" : "deactivating") :
                socketOn ? "listening" : (root.states[key] || "unknown")
              Item {
                width: parent.width
                height: Style.space(34)
                visible: !entry.index || root.group(entry.key) !== root.group(root.displayed[entry.index-1])
                Label {
                  id: section
                  anchors.verticalCenter: parent.verticalCenter
                  text: trn.t(root.group(entry.key)).toUpperCase()
                  font.pixelSize: Style.font.bodySmall
                  font.letterSpacing: 1.3
                  font.bold: true
                  opacity: 0.7
                }
                Rule { anchors.verticalCenter: parent.verticalCenter; anchors.left: section.right; anchors.leftMargin: Style.space(12); anchors.right: parent.right }
              }
              Rectangle {
                width: parent.width
                height: Math.max(Style.space(42),control.height+Style.space(4))
                radius: Style.cornerRadius
                color: Qt.alpha(root.accent, root.confirmKey === entry.key ? 0.17 : hover.hovered ? 0.085 : 0)
                Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                HoverHandler { id: hover }
                Row {
                  anchors.fill: parent
                  spacing: Style.space(5)
                  Label {
                    width: Style.space(32)
                    horizontalAlignment: Text.AlignHCenter
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Style.font.icon
                    text: root.glyphs[root.names.indexOf(entry.key)] || ""
                    color: entry.up ? root.accent : root.ink
                    opacity: entry.up ? 1 : 0.7
                  }
                  Label {
                    width: parent.width - Style.space(32+20) - stateBox.width - control.width - logBtn.width
                    anchors.verticalCenter: parent.verticalCenter
                    text: trn.t(entry.key)
                    elide: Text.ElideRight
                    font.bold: hover.hovered
                  }
                  Row {
                    id: stateBox
                    width: Style.space(103)
                    spacing: Style.space(7)
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: entry.result === "inactive" ? 0.65 : 1
                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(7); height: width; radius: width/2
                      color: entry.up || entry.pending ? root.accent : entry.result === "failed" ? Commons.Color.urgent : "transparent"
                      border.width: entry.up || entry.pending || entry.result === "failed" ? 0 : 1
                      border.color: entry.socketOn ? root.accent : root.ink
                    }
                    Label {
                      font.pixelSize: Style.font.bodySmall
                      text: !root.loaded ? "…" : trn.t(["active","inactive","failed","activating","deactivating","listening"].includes(entry.result) ? entry.result : "unknown")
                    }
                  }
                  Action {
                    id: control
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(86)
                    enabled: !worker.running && ["active","inactive","failed"].includes(root.states[entry.key])
                    text: trn.t(entry.socketOn ? "manage" : entry.up ? "stop" : "start")
                    iconText: entry.socketOn ? "󰘮" : entry.up ? "󰓛" : "󰐊"
                    foreground: entry.up ? root.ink : root.accent
                    onClicked: root.choose(entry.key)
                  }
                  Action {
                    id: logBtn
                    anchors.verticalCenter: parent.verticalCenter
                    iconText: "󰧭"
                    tooltipText: trn.t("logs")
                    onClicked: root.showLogs(entry.key)
                  }
                }
              }
            }
          }
          Label { visible: !root.displayed.length; text: trn.t("noServices"); topPadding: Style.space(20) }
        }
      }
      Pane {
        id: journal
        visible: !!root.detail
        step: Style.space(124)
        longList: true
        contentHeight: logText.implicitHeight
        Column {
          id: logText
          width: journal.width - Style.space(16)
          spacing: Style.space(4)
          Label {
            visible: !entries.count
            text: worker.running ? trn.t("loading") : root.warningsOnly ? trn.t("noWarnings") : trn.t("empty")
          }
          Repeater {
            id: entries
            model: root.warningsOnly ? root.issues : root.logLines
            delegate: Item {
              required property var modelData
              width: logText.width
              height: Math.max(Style.space(15), lineText.implicitHeight)
              readonly property string level: modelData.level
              readonly property bool dark: Commons.Color.popups.background.hslLightness < 0.5
              readonly property color tone: level === "error" ? Commons.Color.urgent :
                level === "warning" ? Commons.Color.warning :
                level === "success" ? (dark ? "#91d6a4" : "#216735") :
                level === "info" ? (dark ? "#91c9f8" : "#245a91") : root.ink
              Rectangle {
                width: Style.space(3)
                height: parent.height
                radius: 1
                color: parent.tone
                opacity: parent.level === "normal" || parent.level === "debug" ? 0.17 : 0.85
              }
              Label {
                id: lineText
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                width: parent.width - Style.space(10)
                wrapMode: Text.Wrap
                lineHeight: 1.24
                font.pixelSize: Style.font.bodySmall
                color: parent.tone
                opacity: parent.level === "debug" ? 0.65 : 1
                text: parent.modelData.message
              }
            }
          }
        }
      }
      Column {
        id: feedback
        width: parent.width
        spacing: Style.space(7)
        visible: !!root.errorText || !!root.confirmKey
        Rule { width: parent.width }
        Label {
          width: parent.width
          wrapMode: Text.Wrap
          maximumLineCount: 4
          elide: Text.ElideRight
          text: root.errorText || (!root.confirmKey ? "" : trn.t(root.confirmKey === "sshd" && root.states.sshd !== "active" ? "sshStart" : "warn."+root.confirmKey))
        }
        Row {
          visible: !!root.confirmKey
          spacing: Style.space(8)
          Action { text: trn.t("cancel"); onClicked: root.confirmKey = "" }
          Action {
            visible: root.states[root.confirmKey] !== "active"
            bordered: true
            text: trn.t("start")
            onClicked: root.request("start",root.confirmKey)
          }
          Action {
            visible: root.confirmKey === "docker" || root.states[root.confirmKey] === "active"
            bordered: true
            text: trn.t("stop")
            onClicked: root.request("stop",root.confirmKey)
          }
        }
      }
    }
  }
}
