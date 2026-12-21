import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
    id: root
    moduleName: "hamid.vpn"
    implicitWidth: shield.implicitWidth
    implicitHeight: shield.implicitHeight
    property bool popupOpen: false
    property string provider: "n"
    property string mode: "residential"
    property string selected: ""
    property bool starred: false
    property string message: ""
    property string job: ""
    property bool pickActive: false
    property var dataSet: ({})
    property var details: ({})
    readonly property bool busy: worker.running && job !== "status"
    readonly property bool nord: provider === "n"
    readonly property string statusKey: dataSet[provider] || "checking"
    readonly property string other: dataSet[nord ? "m" : "n"] || "checking"
    readonly property bool online: isUp(statusKey)
    readonly property bool needsPick: !online && !setup && !selected && (search.text.trim().length > 0 || starred)
    readonly property bool blocked: !["disconnected","missing","stopped","login"].includes(other) && !(!nord && dataSet.nordIdle)
    property var names: ({})
    property var choices: ({})
    readonly property var stars: choices.stars || []
    readonly property var available: Object.keys(cities).length ? Object.keys(cities) : choices[indexKey] || []
    readonly property string setup: ["access","stopped","login"].includes(statusKey) ? statusKey : ""
    readonly property color ink: Commons.Color.popups.text
    readonly property color paper: Commons.Color.popups.background
    readonly property color accent: Commons.Color.accent
    readonly property color muted: mix(ink, 0.7)
    readonly property color tone: online ? "#39c6a0" : accent
    readonly property color onAccent: accent.hslLightness > 0.54 ? "#10121a" : "#ffffff"
    property var indexes: ({})
    property string expanded: ""
    property string loadingMode: ""
    property bool nordSignedIn: false
    readonly property string indexKey: nord ? "n" : mode
    readonly property var cities: indexes[indexKey] || ({})
    readonly property string searchHint: l.t("searchCity")
    function cityName(id) {
        return id.replace(/_/g, " ").replace(/(^|[ -])\w/g, x => x.toUpperCase())
    }
    function destination(key) {
        return key.length > 2 ? cityName(key.slice(3)) + ", " + key.slice(0,2) : names[key] || ""
    }
    function refreshCities() {
        if (catalog.running) return
        loadingMode = indexKey
        message = ""
        catalog.command = ["/usr/bin/python", decodeURIComponent(Qt.resolvedUrl("catalog.py").toString().slice(7)), indexKey]
        catalog.running = true
    }
    Process {
        id: catalog
        stdout: StdioCollector { waitForEnd: true }
        onExited: {
            try {
                let d = JSON.parse(stdout.text)
                if (d.rows) {
                    let updated = Object.assign({}, root.indexes)
                    updated[root.loadingMode] = d.rows
                    root.indexes = updated
                }
                if (root.loadingMode === root.indexKey)
                    root.message = d.error || (d.partial ? "partial" : "")
            } catch(e) { root.message = "failed" }
        }
    }
    readonly property var results: {
        let q = search.text.trim().toLowerCase().replace(/_/g, " ")
        let codes = available.length ? available.slice() : Object.keys(names)
        let rows = []
        for (let c of codes) {
            if (!names[c] || (starred && !stars.includes(c))) continue
            let match = !q || c.toLowerCase().startsWith(q) || names[c].toLowerCase().includes(q)
            let children = cities[c] || []
            if (q && expanded === "-" + c) children = []
            else if (q && expanded !== c)
                children = children.filter(id => id.replace(/_/g, " ").toLowerCase().includes(q))
            else if (expanded !== c) children = []
            if (match || children.length || expanded === "-" + c) rows.push({code:c, match:match, children:children})
        }
        rows.sort((a,b) => Number(b.code.toLowerCase() === q)-Number(a.code.toLowerCase() === q) ||
            Number(b.match)-Number(a.match) ||
            Number(stars.includes(b.code))-Number(stars.includes(a.code)) ||
            names[a.code].localeCompare(names[b.code]))
        let out = []
        for (let row of rows) {
            out.push(row.code)
            for (let city of row.children) out.push(row.code + ":" + city)
        }
        return out
    }
    Translations { id: l; directory: Qt.resolvedUrl("i18n") }
    function mix(c, alpha) { return Qt.rgba(c.r,c.g,c.b,alpha) }
    function isUp(s) { return s === "connected" || s === "interface" }
    function close() { popupOpen = false }
    function choose(p) {
        if (busy) return
        expanded = ""
        provider = p
        selected = ""
        search.clear()
        starred = false
        message = ""
        list.positionViewAtBeginning()
    }
    function request(op, code) {
        if (worker.running) return
        job = op
        if (op !== "status") message = ""
        worker.command = ["/usr/bin/python", decodeURIComponent(Qt.resolvedUrl("vpn.py").toString().slice(7)),
                          op, provider, (code || "").slice(0,2), mode, op === "connect" ? (code || "").slice(3) : ""]
        worker.running = true
        if (op === "login") close()
    }
    function primary() {
        if (!main.enabled) return
        request(online ? "disconnect" : setup === "stopped" ? "start" : setup || "connect", selected)
    }
    function subtitle() {
        if (busy) return l.t("doing."+job)
        if (online && nord) return [dataSet.city,dataSet.place,dataSet.tech,dataSet.uptime].filter(Boolean).join(" · ") || l.t("link")
        if (online) return [details.location,details.town,details.kind,details.time].filter(Boolean).join(" · ") || l.t("link")
        if (blocked && !setup) return l.t("blocked").arg(nord ? "Mysterium" : "NordVPN")
        return l.t("hint."+statusKey)
    }
    onPopupOpenChanged: if (popupOpen) {
        pickActive = true
        search.clear()
        message = ""
        request("status")
        account.running = true
    }
    Process {
        id: account
        command: ["/usr/bin/python", decodeURIComponent(Qt.resolvedUrl("vpn.py").toString().slice(7)), "account"]
        onExited: (code, state) => { root.nordSignedIn = code === 0 }
    }
    Process {
        id: worker
        stdout: StdioCollector { waitForEnd: true }
        onExited: (code, state) => {
            try {
                let d = JSON.parse(stdout.text)
                if (d.n) {
                    if (!Object.keys(root.names).length) root.names = d.countries
                    if (JSON.stringify(root.choices) !== JSON.stringify(d.choices)) root.choices = d.choices
                    if (d.indexes && !catalog.running && JSON.stringify(root.indexes) !== JSON.stringify(d.indexes)) root.indexes = d.indexes
                    if (d.error === "login" && root.nord) root.nordSignedIn = false
                    root.dataSet = d
                    if (root.isUp(d.n)) root.nordSignedIn = true
                    if (root.pickActive) {
                        root.pickActive = false
                        if (root.isUp(d.m) || root.isUp(d.n)) root.choose(root.isUp(d.n) ? "n" : "m")
                    }
                    if (!root.isUp(d.m)) root.details = ({})
                    if (root.job === "details" && !d.error) root.details = d
                    if (root.job === "list" && !d.error) {
                        root.selected = ""
                        root.starred = false
                        search.clear()
                    }
                }
                if (d.error) root.message = d.error === "login" ? "authNeeded" : d.error
                else if (root.job === "status" && root.online) root.message = ""
            } catch(e) { root.message = "failed" }
        }
    }
    Timer {
        interval: 6000
        running: root.popupOpen && !worker.running
        repeat: true
        onTriggered: root.request("status")
    }
    WidgetButton {
        id: shield
        anchors.fill: parent
        bar: root.bar
        text: root.busy ? "󰔟" : root.isUp(root.dataSet.m) || root.isUp(root.dataSet.n) ? "󰦝" : "󰒙"
        HoverHandler { onHoveredChanged: if (hovered && !root.popupOpen) root.request("status") }
        tooltipText: l.t("title")
        onPressed: root.popupOpen ? root.close() : root.popupOpen = true
    }
    component Label: Text {
        textFormat: Text.PlainText
        color: root.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Action: Rectangle {
        id: a
        property string caption: ""
        property bool picked: false
        property bool primary: false
        property color tint: root.accent
        property bool flat: false
        signal clicked()
        implicitWidth: name.implicitWidth + Style.space(20)
        implicitHeight: Style.space(32)
        radius: Style.space(8)
        color: primary ? tint : root.mix(picked ? tint : root.ink, hit.containsMouse ? 0.16 : picked ? 0.13 : flat ? 0 : 0.055)
        border.width: activeFocus || picked ? 1 : 0
        border.color: activeFocus ? root.ink : root.mix(tint, 0.52)
        opacity: !enabled ? 0.48 : hit.pressed ? 0.7 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: caption
        Accessible.onPressAction: if (enabled) clicked()
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        Label {
            id: name
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0,a.width-Style.space(8)))
            text: a.caption
            font.bold: a.primary || a.picked
            color: a.primary ? root.onAccent : a.picked ? root.ink : root.muted
        }
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: a.clicked()
        }
        Behavior on color { ColorAnimation { duration: Style.duration(110) } }
    }

    KeyboardPanel {
        id: panel
        anchorItem: root
        bar: root.bar
        owner: root
        open: root.popupOpen
        yielding: root.busy
        focusTarget: search.visible ? search : body
        contentWidth: fittedContentWidth(Style.space(402))
        contentHeight: fittedContentHeight(Style.space(root.online ? (root.message ? 288 : 248) : 532))
        Item {
            id: body
            anchors.fill: parent
            Keys.onEscapePressed: { if (search.text) search.clear(); else root.close() }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Tab && event.modifiers & Qt.ControlModifier) {
                    root.choose(root.nord ? "m":"n")
                    event.accepted = true
                }
            }
            ColumnLayout {
                anchors.fill: parent
                spacing: Style.space(10)
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: l.t("title"); font.pixelSize: Style.font.subtitle; font.bold: true; Layout.fillWidth: true }
                    Action {
                        caption: l.t("login")
                        visible: (!root.nord || !account.running) && root.statusKey === "disconnected" && (root.nord ? !root.nordSignedIn : !root.dataSet.signedIn)
                        enabled: !worker.running && !["access","stopped","missing","relogin"].includes(root.statusKey)
                        flat: true
                        onClicked: root.request("login")
                    }
                    Action {
                        caption: "󰅖"
                        Accessible.name: l.t("close")
                        flat: true
                        onClicked: root.close()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(6)
                    Repeater {
                        model: ["n","m"]
                        Action {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: Style.space(38)
                            caption: (modelData === "n" ? "NordVPN" : "Mysterium") + (root.isUp(root.dataSet[modelData]) ? "  ●" : "")
                            picked: root.provider === modelData
                            enabled: !root.busy
                            onClicked: root.choose(modelData)
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Style.space(94)
                    radius: Style.space(12)
                    clip: true
                    color: root.mix(root.tone, 0.085)
                    Canvas {
                        id: globe
                        anchors.right: parent.right
                        anchors.rightMargin: -Style.space(21)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(147)
                        height: width
                        property color paintColor: root.tone
                        onPaintColorChanged: requestPaint()
                        onPaint: {
                            let ctx = getContext("2d"), r = width * 0.46
                            ctx.reset()
                            ctx.translate(width/2,width/2)
                            ctx.rotate(-0.36)
                            ctx.strokeStyle = root.mix(paintColor,0.32)
                            ctx.lineWidth = 1
                            for (let f of [1,0.82,0.5,0.15]) {
                                ctx.beginPath(); ctx.ellipse(-r*f,-r,2*r*f,2*r); ctx.stroke()
                            }
                            for (let j=-3;j<=3;j++) {
                                let y=r*j/4, x=Math.sqrt(r*r-y*y)
                                ctx.beginPath(); ctx.moveTo(-x,y); ctx.quadraticCurveTo(0,y+x*0.28,x,y); ctx.stroke()
                            }
                        }
                    }
                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: Style.space(14)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - Style.space(132)
                        spacing: Style.space(5)
                        Label {
                            text: root.busy ? l.t("working") : l.t(root.statusKey)
                            font.bold: true
                            font.pixelSize: Style.space(19)
                            width: parent.width
                        }
                        Label {
                            width: parent.width
                            text: root.subtitle()
                            wrapMode: Text.WordWrap
                            maximumLineCount: 3
                            color: root.muted
                        }
                    }
                }
                RowLayout {
                    visible: !root.nord && !root.online
                    Layout.fillWidth: true
                    Label { text: l.t("type"); color: root.muted; Layout.fillWidth: true }
                    Repeater {
                        model: ["residential","hosting"]
                        Action {
                            required property string modelData
                            caption: l.t(modelData)
                            picked: root.mode === modelData
                            enabled: !root.busy
                            onClicked: { root.expanded = ""; root.mode = modelData; root.selected = ""; root.message = "" }
                        }
                    }
                }
                RowLayout {
                    visible: !root.online
                    Layout.fillWidth: true
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(36)
                        radius: Style.space(8)
                        color: root.mix(root.ink,0.045)
                        border.width: 1
                        border.color: root.mix(search.activeFocus ? root.accent : root.ink,search.activeFocus ? 0.65 : 0.12)
                        Label { anchors.left: parent.left; anchors.leftMargin: Style.space(11); anchors.verticalCenter: parent.verticalCenter; text: "󰍉"; color: root.muted }
                        TextInput {
                            id: search
                            anchors.fill: parent
                            anchors.leftMargin: Style.space(32)
                            anchors.rightMargin: Style.space(8)
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            color: root.ink
                            selectionColor: root.accent
                            clip: true
                            maximumLength: 50
                            selectByMouse: true
                            enabled: !root.busy
                            Accessible.name: root.searchHint
                            onTextChanged: { root.expanded = ""; if (text) root.selected = ""; list.currentIndex = 0; list.positionViewAtBeginning() }
                            Keys.onDownPressed: list.incrementCurrentIndex()
                            Keys.onUpPressed: list.decrementCurrentIndex()
                            onAccepted: if (list.currentIndex >= 0 && list.currentIndex < root.results.length) {
                                let i = list.currentIndex
                                if (i === 0 && root.results[1] && root.results[1].length > 2 &&
                                    !root.names[root.results[0]].toLowerCase().includes(text.trim().toLowerCase()) &&
                                    root.results[0].toLowerCase() !== text.trim().toLowerCase()) i++
                                root.selected = root.results[i]
                                main.forceActiveFocus()
                            }
                            Label { anchors.fill: parent; visible: !search.text; text: root.searchHint; color: root.muted }
                        }
                    }
                    Action {
                        caption: root.starred ? "★" : "☆"
                        Accessible.name: l.t("favorites")
                        picked: root.starred
                        onClicked: { root.starred = !root.starred; root.selected = "" }
                    }
                }
                RowLayout {
                    visible: !root.online
                    Layout.fillWidth: true
                    Label {
                        text: root.starred ? l.t("favorites") : root.available.length ? l.t("available") : l.t("all")
                        color: root.muted
                        Layout.fillWidth: true
                    }
                    Action {
                        flat: true
                        caption: l.t(catalog.running ? "indexing" : "load")
                        enabled: !catalog.running && !worker.running && !["missing","stopped","access","relogin"].includes(root.statusKey)
                        onClicked: root.refreshCities()
                    }
                }
                ListView {
                    id: list
                    visible: !root.online
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.results
                    keyNavigationWraps: true
                    delegate: Rectangle {
                        id: row
                        required property string modelData
                        required property int index
                        readonly property string code: modelData.slice(0,2)
                        readonly property bool child: modelData.length > 2
                        readonly property bool opened: !child && (root.results[index+1] || "").length > 2
                        width: ListView.view.width
                        height: Style.space(35)
                        radius: Style.space(7)
                        color: root.mix(root.selected === modelData ? root.accent : root.ink,
                                        root.selected === modelData ? 0.17 : area.containsMouse || (search.activeFocus && ListView.isCurrentItem && search.text) ? 0.08 : 0)
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            enabled: !root.busy
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.selected = root.selected === row.modelData ? "" : row.modelData
                                list.currentIndex = row.index
                            }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Style.space(10)
                            spacing: Style.space(10)
                            Action {
                                visible: !row.child
                                flat: true
                                Layout.preferredWidth: Style.space(26)
                                caption: row.opened ? "▾" : "▸"
                                Accessible.name: l.t("expand").arg(root.names[row.code])
                                enabled: !!(root.cities[row.code] || []).length || !root.cities[row.code]
                                onClicked: {
                                    if (!root.cities[row.code]) root.refreshCities()
                                    root.expanded = row.opened ? (search.text.trim() ? "-" + row.code : "") : row.code
                                }
                            }
                            Label {
                                text: row.child ? "╰" : row.code
                                Layout.leftMargin: row.child ? Style.space(44) : 0
                                color: row.child ? root.muted : root.accent
                                font.bold: !row.child
                            }
                            Label {
                                text: row.child ? root.cityName(row.modelData.slice(3)) : root.names[row.code] || ""
                                Layout.fillWidth: true
                            }
                            Label { text: "✓"; visible: root.selected === row.modelData; color: root.accent }
                            Action {
                                visible: !row.child
                                caption: root.stars.includes(row.modelData) ? "★" : "☆"
                                Accessible.name: l.t("favorite").arg(root.names[row.modelData])
                                flat: true
                                activeFocusOnTab: false
                                enabled: !worker.running
                                onClicked: root.request("star",row.modelData)
                            }
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: !list.count
                        text: l.t(root.starred && !root.stars.length ? "noStars" : catalog.running ? "indexing" : "noResults")
                        color: root.muted
                    }
                }
                Item { visible: root.online; Layout.fillHeight: true }
                Label {
                    visible: !!root.message
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: root.message ? l.t(root.message) : ""
                    color: root.ink
                    maximumLineCount: 3
                }
                RowLayout {
                    Layout.fillWidth: true
                    Action {
                        visible: root.online && !root.nord
                        caption: l.t("details")
                        enabled: !worker.running
                        onClicked: root.request("details")
                    }
                    Action {
                        visible: !!root.selected && !root.online
                        caption: l.t("reset")
                        enabled: !root.busy
                        onClicked: { root.selected = ""; search.clear() }
                    }
                    Action {
                        id: main
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(42)
                        primary: !root.online
                        picked: root.online
                        enabled: !worker.running && !root.needsPick && (root.online || !!root.setup || (root.statusKey === "disconnected" && !root.blocked))
                        caption: root.busy ? l.t("working") : root.online ? l.t("disconnect")
                                 : root.setup ? l.t("fix."+root.setup)
                                 : root.needsPick ? l.t("pick")
                                 : root.selected ? l.t("connect").arg(root.destination(root.selected))
                                 : l.t(root.nord ? "quick" : "profile")
                        onClicked: root.primary()
                    }
                }
            }
        }
    }
}
