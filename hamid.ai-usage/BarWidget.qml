import QtQuick
import QtQuick.Effects
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "pace.js" as Pace

BarWidget {
  id: root
  moduleName: "hamid.ai-usage"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var providers: []
  property real now: Date.now() / 1000
  property bool popupOpen: false
  // Set by the card's switch, until the saved setting comes back round.
  property string chosenDisplay: ""
  readonly property bool showLeft: (chosenDisplay || setting("display", "used")) === "left"
  readonly property int interval: Number(setting("refreshIntervalSec", 300))
  readonly property string script: decodeURIComponent(Qt.resolvedUrl("usage.py").toString().slice(7))
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)
  readonly property bool nearLimit: providers.some(function(p) {
    return p.windows.some(function(w) { return !Pace.passed(w, now) && w.percent >= 85 })
  })

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  onSettingsChanged: chosenDisplay = ""

  function close() { popupOpen = false }
  function number(v) { return Commons.I18n.formatNumber(v) }
  function shown(percent) { return root.showLeft ? 100 - percent : percent }
  function percentText(w) {
    return !w || Pace.passed(w, now) ? "\u2014" : strings.t("percent").arg(number(shown(w.percent)))
  }
  function barText(p) {
    var highest = p.windows.reduce(function(top, w) {
      return !Pace.passed(w, now) && (!top || w.percent > top.percent) ? w : top
    }, null)
    return percentText(highest) + (p.status === "ok" ? "" : "*")
  }
  function iconFor(id) { return Qt.resolvedUrl(id === "claude" ? "icons/claude.svg" : "icons/openai.svg") }
  function toggleDisplay() {
    var next = root.showLeft ? "used" : "left"
    root.chosenDisplay = next
    if (root.bar) root.bar.run("omarchy bar set hamid.ai-usage display " + next)
  }
  function windowName(w) {
    if (w.kind === "session") return strings.t("session")
    if (w.kind === "weekly") return strings.t("weekly")
    return w.scope || strings.t("other")
  }
  // Claude reports times a fraction short of the minute, so round before formatting.
  function dateAt(seconds) { return new Date(Math.round(seconds / 60) * 60000) }
  function clock(seconds) { return dateAt(seconds).toLocaleTimeString(locale, Locale.ShortFormat) }
  function day(seconds, format) { return dateAt(seconds).toLocaleDateString(locale, format) }
  function resetText(w) {
    if (!w.resets) return ""
    var left = Math.floor((w.resets - now) / 60)
    if (left <= 0) return strings.t("reset.passed")
    var days = Math.floor(left / 1440), hours = Math.floor(left % 1440 / 60), minutes = left % 60
    var wait = days > 0 ? strings.t("reset.days").arg(number(days)).arg(number(hours))
      : hours > 0 ? strings.t("reset.hours").arg(number(hours)).arg(number(minutes))
      : strings.t("reset.minutes").arg(number(minutes))
    return strings.t("reset.at").arg(day(w.resets, "ddd d MMM")).arg(clock(w.resets)).arg(wait)
  }
  function budgetText(w) {
    var share = Pace.perDay(w, now)
    if (share < 0) return ""
    if (w.resets - now <= 86400) return strings.t("budget.last").arg(number(share))
    return strings.t("budget.day").arg(number(share))
  }
  function verdictText(v) {
    if (v.state === "full") return strings.t("verdict.full")
    if (v.state === "ok") return strings.t("verdict.ok")
    if (v.state !== "out") return ""
    return strings.t("verdict.out").arg(v.at - now < 86400 ? clock(v.at) : day(v.at, "ddd"))
  }
  function ticketCount(p) {
    return (p.resets || []).reduce(function(sum, r) { return sum + r.count }, 0)
  }
  function ticketLine(r) {
    var text = "\u{1F39F} " + strings.t("resets.clears." + r.clears)
    return r.expires ? text + " \u00b7 " + strings.t("resets.expires").arg(day(r.expires, "ddd d MMM")) : text
  }
  function refresh(maxAge) {
    if (fetcher.running) return
    fetcher.command = ["/usr/bin/python3", "-I", root.script, "--max-age", String(maxAge)]
    fetcher.running = true
  }

  Process {
    id: fetcher
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          root.now = Date.now() / 1000
          root.providers = data.providers
        } catch (error) {
          console.warn("ai-usage: unreadable output", error)
        }
      }
    }
  }

  Component.onCompleted: refresh(60)
  Timer {
    interval: Math.max(60, root.interval) * 1000
    running: root.interval > 0
    repeat: true
    onTriggered: root.refresh(60)
  }
  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: root.now = Date.now() / 1000
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    readonly property bool marks: !root.vertical && root.providers.length > 0
    text: marks ? "" : "󰚩"
    labelVisible: !marks
    hasVisualContent: true
    fixedWidth: marks ? row.implicitWidth + scaledHorizontalMargin * 2 : -1
    active: root.nearLimit
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refresh(0)
      } else {
        root.popupOpen = !root.popupOpen
        root.now = Date.now() / 1000
        if (root.popupOpen) root.refresh(60)
      }
    }

    Row {
      id: row
      visible: button.marks
      anchors.centerIn: parent
      spacing: Style.space(10)
      readonly property color ink: button.active ? button.activeColor : button.foreground

      Repeater {
        model: root.providers

        Row {
          id: mark
          required property var modelData
          spacing: Style.space(4)

          Mark { anchors.verticalCenter: parent.verticalCenter; source: root.iconFor(mark.modelData.id); tint: row.ink }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.barText(mark.modelData)
            color: row.ink
            font.family: button.fontFamily
            font.pixelSize: button.fontSize
          }
        }
      }
    }
  }

  // A monochrome SVG tinted to whatever color the text beside it has.
  component Mark: Item {
    property url source
    property color tint
    width: Style.font.body
    height: width

    Image {
      id: art
      anchors.fill: parent
      visible: false
      source: parent.source
      sourceSize: Qt.size(width * 2, height * 2)
      fillMode: Image.PreserveAspectFit
    }
    MultiEffect {
      anchors.fill: art
      source: art
      colorization: 1
      colorizationColor: parent.tint
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Note: Label {
    opacity: 0.6
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.WordWrap
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(18)

      Label {
        visible: !root.providers.length
        text: strings.t("loading")
      }

      Repeater {
        model: root.providers

        Column {
          id: card
          required property var modelData
          readonly property var verdict: modelData.status === "ok"
            ? Pace.verdict(modelData.windows, root.now) : { state: "", at: 0 }
          readonly property int tickets: root.ticketCount(modelData)
          width: column.width
          spacing: Style.space(8)

          Item {
            width: parent.width
            height: title.implicitHeight

            Row {
              id: title
              spacing: Style.space(6)
              Mark {
                anchors.verticalCenter: parent.verticalCenter
                source: root.iconFor(card.modelData.id)
                tint: Commons.Color.popups.text
              }
              Label {
                text: card.modelData.name
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }
              Label {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                text: card.modelData.plan
                opacity: 0.5
              }
              Label {
                anchors.verticalCenter: parent.verticalCenter
                visible: card.tickets > 0
                text: "\u{1F39F} \u00d7" + root.number(card.tickets)
              }
            }
            Label {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              readonly property bool warn: card.verdict.state === "out" || card.verdict.state === "full"
              text: root.verdictText(card.verdict)
              color: warn ? Commons.Color.urgent : Commons.Color.popups.text
              opacity: warn ? 1 : 0.6
            }
          }

          Note {
            width: parent.width
            visible: card.modelData.status !== "ok"
            text: strings.t("status." + card.modelData.status + "." + card.modelData.id)
          }

          Repeater {
            model: card.modelData.windows

            Column {
              id: limit
              required property var modelData
              readonly property bool passed: Pace.passed(modelData, root.now)
              readonly property real gone: Pace.elapsed(modelData, root.now)
              readonly property bool hot: !passed
                && (modelData.percent >= 85 || Pace.runsOut(modelData, root.now) > 0)
              readonly property real indent: Style.space(52)
              width: card.width
              spacing: Style.space(2)

              Item {
                width: parent.width
                height: name.implicitHeight

                Label { id: name; text: root.windowName(limit.modelData); width: limit.indent; elide: Text.ElideRight }
                Rectangle {
                  id: track
                  x: limit.indent
                  width: parent.width - limit.indent - value.width - Style.space(10)
                  height: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  radius: Style.space(2)
                  color: Qt.alpha(Commons.Color.popups.text, 0.15)

                  Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: limit.passed ? 0 : parent.width * root.shown(limit.modelData.percent) / 100
                    color: limit.hot ? Commons.Color.urgent : Commons.Color.accent
                  }
                  // Where an even pace would have the bar by now.
                  Rectangle {
                    visible: limit.gone >= 0
                    x: Math.round((track.width - width) * (root.showLeft ? 1 - limit.gone : limit.gone))
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(2, Style.space(2))
                    height: parent.height + Style.space(6)
                    color: Commons.Color.popups.text
                  }
                }
                Label {
                  id: value
                  anchors.right: parent.right
                  width: Style.space(root.showLeft ? 72 : 40)
                  horizontalAlignment: Text.AlignRight
                  text: root.showLeft && !limit.passed
                    ? strings.t("left").arg(root.number(root.shown(limit.modelData.percent)))
                    : root.percentText(limit.modelData)
                }
              }
              Note {
                x: limit.indent
                width: parent.width - x
                visible: text !== ""
                text: root.resetText(limit.modelData)
              }
              Note {
                x: limit.indent
                width: parent.width - x
                visible: text !== ""
                text: root.budgetText(limit.modelData)
              }
            }
          }

          Repeater {
            model: card.modelData.resets || []

            Note {
              required property var modelData
              width: card.width
              text: root.ticketLine(modelData)
              color: Commons.Color.accent
              opacity: 1
            }
          }
        }
      }

      Label {
        anchors.right: parent.right
        visible: root.providers.length > 0
        text: (root.showLeft ? strings.t("show.left") : strings.t("show.used")) + " \u21c4"
        opacity: toggle.containsMouse ? 1 : 0.5
        font.pixelSize: Style.font.bodySmall

        MouseArea {
          id: toggle
          anchors.fill: parent
          anchors.margins: -Style.space(6)
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleDisplay()
        }
      }
    }
  }
}
