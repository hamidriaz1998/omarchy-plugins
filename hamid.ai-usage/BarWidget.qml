import QtQuick
import QtQuick.Effects
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "hamid.ai-usage"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var providers: []
  property real now: Date.now() / 1000
  property bool popupOpen: false
  readonly property int interval: Number(setting("refreshIntervalSec", 300))
  readonly property string script: decodeURIComponent(Qt.resolvedUrl("usage.py").toString().slice(7))
  readonly property bool nearLimit: providers.some(function(p) {
    return p.windows.some(function(w) { return !expiredWindow(w) && w.percent >= 85 })
  })

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { popupOpen = false }
  function expiredWindow(w) { return w.resets > 0 && w.resets <= now }
  function percentText(w) {
    return !w || expiredWindow(w) ? "\u2014" : strings.t("percent").arg(Commons.I18n.formatNumber(w.percent))
  }
  function barText(p) {
    var highest = p.windows.reduce(function(top, w) {
      return !expiredWindow(w) && (!top || w.percent > top.percent) ? w : top
    }, null)
    return percentText(highest) + (p.status === "ok" ? "" : "*")
  }
  function iconFor(id) { return Qt.resolvedUrl(id === "claude" ? "icons/claude.svg" : "icons/openai.svg") }
  function resetLine(r) {
    var text = strings.tn("resets.count", r.count).arg(Commons.I18n.formatNumber(r.count))
      + " \u00b7 " + strings.t("resets.clears." + r.clears)
    if (!r.expires) return text
    var when = new Date(r.expires * 1000).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
    return text + " \u00b7 " + strings.t("resets.expires").arg(when)
  }
  function windowName(w) {
    if (w.kind === "session") return strings.t("session")
    if (w.kind === "weekly") return strings.t("weekly")
    return w.scope ? strings.t("weekly.scoped").arg(w.scope) : strings.t("other")
  }
  function resetText(w) {
    if (!w.resets) return ""
    var left = Math.floor((w.resets - now) / 60)
    if (left <= 0) return strings.t("reset.passed")
    var days = Math.floor(left / 1440), hours = Math.floor(left % 1440 / 60), minutes = left % 60
    var n = function(v) { return Commons.I18n.formatNumber(v) }
    var wait = days > 0 ? strings.t("reset.days").arg(n(days)).arg(n(hours))
      : hours > 0 ? strings.t("reset.hours").arg(n(hours)).arg(n(minutes))
      : strings.t("reset.minutes").arg(n(minutes))
    // Claude reports times a fraction short of the minute, so round before formatting.
    var when = new Date(Math.round(w.resets / 60) * 60000)
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return strings.t("reset.at").arg(wait)
      .arg(when.toLocaleDateString(locale, "ddd d MMM"))
      .arg(when.toLocaleTimeString(locale, Locale.ShortFormat))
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

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(14)

      Label {
        visible: !root.providers.length
        text: strings.t("loading")
      }

      Repeater {
        model: root.providers

        Column {
          id: card
          required property var modelData
          width: column.width
          spacing: Style.space(6)

          Label {
            text: card.modelData.plan ? card.modelData.name + " \u00b7 " + card.modelData.plan : card.modelData.name
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Label {
            width: parent.width
            visible: card.modelData.status !== "ok"
            wrapMode: Text.WordWrap
            opacity: 0.7
            text: strings.t("status." + card.modelData.status + "." + card.modelData.id)
          }
          Repeater {
            model: card.modelData.windows

            Column {
              id: row
              required property var modelData
              readonly property bool passed: root.expiredWindow(modelData)
              width: card.width
              spacing: Style.space(3)

              Item {
                width: parent.width
                height: name.implicitHeight
                Label { id: name; anchors.left: parent.left; text: root.windowName(row.modelData) }
                Label { anchors.right: parent.right; text: root.percentText(row.modelData) }
              }
              Rectangle {
                width: parent.width
                height: Style.space(4)
                radius: height / 2
                color: Qt.alpha(Commons.Color.popups.text, 0.15)
                Rectangle {
                  height: parent.height
                  radius: parent.radius
                  width: row.passed ? 0 : parent.width * row.modelData.percent / 100
                  color: row.modelData.percent >= 85 ? Commons.Color.urgent : Commons.Color.accent
                }
              }
              Label {
                text: root.resetText(row.modelData)
                width: parent.width
                wrapMode: Text.WordWrap
                visible: text !== ""
                opacity: 0.6
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
          Label {
            width: parent.width
            visible: !(card.modelData.resets || []).length && card.modelData.status === "ok"
            text: strings.t("resets.none")
            opacity: 0.6
            font.pixelSize: Style.font.bodySmall
          }
          Repeater {
            model: card.modelData.resets || []

            Label {
              required property var modelData
              width: card.width
              wrapMode: Text.WordWrap
              text: root.resetLine(modelData)
              color: Commons.Color.accent
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }
    }
  }
}
