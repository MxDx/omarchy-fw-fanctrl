import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.mxdx.fw-fanctrl"
  ipcTarget: "io.github.mxdx.fw-fanctrl"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  // Last good reading from fw-fanctrl, or null when it does not answer.
  property var info: null
  property bool loaded: false
  property string failure: ""
  property bool pollAgain: false
  // Commands still to send, one after another. A step is an argument list, or a
  // function that builds one from the previous reply ("" or null stops there).
  property var steps: []
  property bool busy: false

  // { until, back } for the running boost. Kept in a file, so it still ends on
  // time after the shell restarts.
  property var boost: null
  property bool boostLoaded: false
  readonly property bool boosting: info !== null && info.boosting
  readonly property string boostEnd: boosting && boost
    ? new Date(boost.until).toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat) : ""

  // On unless turned off in the widget's settings.
  readonly property bool alerts: setting("alerts", true) !== false
  property var hotWatch: null
  property var offlineWatch: null

  property var samples: []
  property bool showHistory: false

  property bool editing: false
  // The curve being edited, or "" for a new one.
  property string editName: ""
  // The name to save it as.
  property string editTarget: ""
  property var editPoints: []
  property int editIndex: 0
  // Seconds averaged; editTimed once the slider has changed it.
  property int editAverage: 20
  property bool editTimed: false
  property bool deleteArmed: false
  readonly property var editPoint: editing ? editPoints[editIndex] || editPoints[0] : null
  readonly property string editProblem: editing && info ? Model.nameProblem(editTarget, editName, info.config) : ""
  // Keyboard/hover row: 0 is the management switch, 1 the power switch, 2 the boost
  // switch, then one per curve.
  readonly property int firstCurve: 3
  property int cursorIndex: -1

  readonly property var curves: info ? info.curves : []
  readonly property bool controlled: info !== null && info.controlled
  readonly property bool hot: info !== null && info.temperature >= Model.HOT
  readonly property var cursorCurve: cursorIndex >= firstCurve ? curves[cursorIndex - firstCurve] || null : null

  // Switching with power uses fw-fanctrl's own battery rule, so it goes on
  // working without the bar. The rule only applies while no curve is forced.
  readonly property bool byPower: info !== null && info.isDefault && info.batteryStrategy !== ""
  readonly property bool onBattery: UPower.onBattery
  // Which power source the list is choosing for.
  property bool showBattery: false
  // The curve on the graph: the running one, or the one the chosen source uses.
  readonly property string shownName: !info ? "" : !byPower ? info.strategy
    : showBattery ? info.batteryStrategy : info.defaultStrategy
  readonly property var shownCurve: Model.find(curves, shownName)
  readonly property bool shownRuns: controlled && !boosting && info.strategy === shownName
  // The processor's own sensor. fw-fanctrl follows the hottest one in the
  // laptop, which can be another part. NaN when it cannot be read.
  property real cpuTemperature: NaN
  readonly property string degrees: info ? whole(info.temperature) : ""

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property string barTooltip: info === null ? (loaded ? strings.t("tooltip.offline") : "")
    : controlled && boosting && boost ? strings.t("tooltip.boost").arg(degrees).arg(boostEnd)
    : controlled ? strings.t("tooltip").arg(degrees).arg(whole(info.speed)).arg(info.strategy)
    : strings.t("tooltip.firmware").arg(degrees)

  function whole(value) { return Commons.I18n.formatNumber(Math.round(value)) }

  function poll() {
    if (reader.running) pollAgain = true
    else reader.running = true
  }

  function run(list) {
    if (busy) return
    busy = true
    failure = ""
    steps = list
    nextStep("")
  }

  function nextStep(reply) {
    if (steps.length === 0) { busy = false; poll(); return }
    var step = steps[0]
    steps = steps.slice(1)
    var args = typeof step === "function" ? step(reply) : step
    if (!args) { stop(args === "" ? "failed.size" : "failed"); return }
    writer.command = ["timeout", "5", "fw-fanctrl", "--output-format", "JSON"].concat(args)
    writer.running = true
  }

  function stop(reason) {
    steps = []
    busy = false
    failure = reason
    poll()
  }

  // The service keeps its config in memory, so it reloads first: anything
  // changed by hand in the file is kept rather than written over.
  function changeConfig(change, after) {
    run([["reload"], ["print", "all"], function(reply) {
      var config = Model.configOf(reply)
      if (!config) return null
      var text = change(config)
      return text ? ["set_config", text] : ""
    }].concat(after))
  }

  // While the built-in control runs, a curve has no effect until fw-fanctrl resumes.
  function resumed(list) { return controlled ? list : [["resume"]].concat(list) }

  function selectCurve(name) {
    if (!info || editing) return
    if (!byPower) { run(resumed([["use", name]])); return }
    var battery = showBattery
    changeConfig(function(config) { return Model.withSource(config, battery, name) }, resumed([["reset"]]))
  }

  // Starts with the running curve for both sources; turning it off keeps it.
  function togglePower() {
    if (!info || editing || info.strategy === "") return
    var name = info.strategy, on = !byPower
    showBattery = onBattery
    changeConfig(function(config) {
      return on ? Model.withPower(config, name, name) : Model.withDefault(config, name)
    }, [["reset"]])
  }

  function toggleManaged() { if (info && !editing) run([[controlled ? "pause" : "resume"]]) }

  function toggleBoost() {
    if (!info || editing || busy || !controlled) return
    if (boosting) { endBoost(); return }
    boost = { until: Date.now() + Model.BOOST_TIME, back: info.isDefault ? "" : info.strategy }
    boostFile.setText(JSON.stringify(boost) + "\n")
    if (info.config.strategies[Model.BOOST]) run([["use", Model.BOOST]])
    else changeConfig(Model.withBoost, [["use", Model.BOOST]])
  }

  function endBoost() {
    var back = boost && Model.find(curves, boost.back) ? boost.back : ""
    run([back ? ["use", back] : ["reset"]])
  }

  function checkAlerts() {
    var now = Date.now(), answered = info !== null
    if (answered) {
      var temp = isNaN(cpuTemperature) ? info.temperature : cpuTemperature
      hotWatch = Model.watch(hotWatch, now, temp >= Model.HOT, temp < Model.COOL)
      if (hotWatch.fire) alert("hot", "normal", strings.t("alert.hot").arg(whole(temp)), strings.t("alert.hot.body"))
    }
    // Only once it has worked: without fw-fanctrl installed there is no news.
    if (!answered && !offlineWatch) return
    offlineWatch = Model.watch(offlineWatch, now, !answered, answered)
    if (offlineWatch.fire) alert("offline", "critical", strings.t("alert.offline"), strings.t("alert.offline.body"))
  }

  function alert(key, urgency, title, body) {
    if (alerts && Model.claim(key, Date.now()))
      Quickshell.execDetached(["omarchy-notification-send", "-g", "󰈐", "-u", urgency, title, body])
  }

  function makeDefault() {
    if (!info || info.strategy === "") return
    var name = info.strategy
    changeConfig(function(config) { return Model.withDefault(config, name) }, [["reset"]])
  }

  function startEdit() {
    if (!shownCurve || busy) return
    beginEdit(shownCurve.name, Model.saveName(shownCurve.name, info.config), Model.draft(shownCurve.points), shownCurve.average)
  }

  function beginEdit(from, target, points, average) {
    editName = from
    editTarget = target
    nameField.text = target
    editPoints = points
    editIndex = Math.max(0, points.length - 2)
    editAverage = average
    editTimed = from === ""
    deleteArmed = false
    copied.stop()
    failure = ""
    cursorIndex = -1
    editing = true
  }

  function cancelEdit() {
    editing = false
    editName = ""
    editTarget = ""
    editPoints = []
    editIndex = 0
    deleteArmed = false
    if (nameField.activeFocus) keyCatcher.forceActiveFocus()
  }

  function copyCurve() {
    if (!editing || editProblem !== "") return
    Quickshell.execDetached(["wl-copy", "--", Model.shareText(editTarget, editPoints, editAverage)])
    copied.restart()
  }

  function pasteCurve() { if (info && !editing && !busy) clipboard.running = true }

  // Opens the pasted curve in the editor; nothing changes until it is saved.
  function openShared(text) {
    var shared = Model.parseShared(text)
    if (!info || editing) return
    if (!shared) { failure = "paste.failed"; return }
    beginEdit("", Model.freeName(shared.name, info.config), shared.points, shared.average)
  }

  function saveEdit() {
    if (!editing || busy || editProblem !== "") return
    var source = editName, name = editTarget, points = editPoints
    var assign = byPower, battery = showBattery, average = editTimed ? editAverage : null
    cancelEdit()
    changeConfig(function(config) {
      var text = Model.withCurve(config, source, name, points, average)
      return text && assign ? Model.withSource(JSON.parse(text), battery, name) : text
    }, resumed([assign ? ["reset"] : ["use", name]]))
  }

  function deleteEdit() {
    if (!deleteArmed) { deleteArmed = true; return }
    var name = editName
    cancelEdit()
    changeConfig(function(config) { return Model.withoutCurve(config, name) }, [["reset"]])
  }

  function setAverage(seconds) {
    seconds = Math.max(Model.FASTEST, Math.min(Model.CALMEST, Math.round(seconds)))
    if (seconds === editAverage) return
    deleteArmed = false
    editAverage = seconds
    editTimed = true
  }

  function movePoint(index, temp, speed) {
    deleteArmed = false
    editPoints = Model.movePoint(editPoints, index, temp, speed)
  }
  function addPoint(temp, speed) {
    var slot = Model.slotFor(editPoints, temp)
    if (slot < 0) return
    editPoints = Model.addPoint(editPoints, temp, speed)
    editIndex = slot
  }
  function removePoint(index) {
    editPoints = Model.removePoint(editPoints, index)
    editIndex = Math.min(editIndex, editPoints.length - 1)
  }

  function activateCursor() {
    if (cursorIndex === 0) toggleManaged()
    else if (cursorIndex === 1) togglePower()
    else if (cursorIndex === 2) toggleBoost()
    else if (cursorCurve) selectCurve(cursorCurve.name)
  }

  onOpenedChanged: {
    cursorIndex = -1
    cancelEdit()
    if (opened) { failure = ""; showBattery = onBattery; poll() }
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: reader
    command: ["timeout", "5", "fw-fanctrl", "--output-format", "JSON", "print", "all"]
    stdout: StdioCollector { id: output }
    onExited: function(code) {
      root.info = Model.underBoost(code === 0 ? Model.parse(output.text) : null, root.boost, root.onBattery)
      root.loaded = true
      if (root.info) root.samples = Model.record(root.samples, Date.now(), root.info.temperature, root.controlled ? root.info.speed : null)
      root.checkAlerts()
      if (root.boosting && root.boostLoaded && Model.boostOver(root.boost, Date.now())) root.endBoost()
      if (root.pollAgain) { root.pollAgain = false; Qt.callLater(root.poll) }
    }
  }

  FileView {
    id: boostFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/fw-fanctrl-boost.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: { root.boost = Model.readBoost(text()); root.boostLoaded = true }
    onLoadFailed: root.boostLoaded = true
    onFileChanged: reload()
  }

  Timer { id: copied; interval: 2000 }

  Process {
    id: clipboard
    command: ["timeout", "2", "wl-paste", "--no-newline", "--type", "text"]
    stdout: StdioCollector { id: pasted }
    onExited: root.openShared(pasted.text)
  }

  Process {
    id: writer
    stdout: StdioCollector { id: reply }
    onExited: function(code) {
      var text = reply.text
      if (code === 0 && Model.succeeded(text)) Qt.callLater(function() { root.nextStep(text) })
      else root.stop("failed")
    }
  }

  // hwmon numbers change between boots, so the sensor is looked up by name.
  Process {
    running: true
    command: ["sh", "-c", "for d in /sys/class/hwmon/hwmon*; do case $(cat \"$d/name\") in k10temp|coretemp) echo \"$d/temp1_input\"; break;; esac; done"]
    stdout: StdioCollector { onStreamFinished: cpuFile.path = Model.sensorPath(text) }
  }
  FileView {
    id: cpuFile
    printErrors: false
    onLoaded: root.cpuTemperature = Model.millidegrees(text())
    onLoadFailed: root.cpuTemperature = NaN
  }

  Timer {
    interval: root.opened ? 2000 : 10000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: { root.poll(); if (cpuFile.path != "") cpuFile.reload() }
  }

  component Label: Text {
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignLeft
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Reading: Column {
    property alias label: caption.text
    property alias value: figure.text
    property alias tint: figure.color
    spacing: Style.space(2)
    Label { id: caption; color: root.dim; font.pixelSize: Style.font.caption }
    Label { id: figure; font.pixelSize: Style.font.title; font.bold: true }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(430))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: nameField.activeFocus
      onMoveRequested: function(dx, dy) {
        if (root.editing) {
          // Left/right walk the points, up/down change the fan speed.
          if (dx !== 0) root.editIndex = Math.max(0, Math.min(root.editPoints.length - 1, root.editIndex + dx))
          else if (root.editPoint) root.movePoint(root.editIndex, root.editPoint.temp, root.editPoint.speed - dy)
        } else if (dx !== 0 && root.byPower) root.showBattery = dx > 0
        else if (dy !== 0 && root.info)
          root.cursorIndex = Math.max(0, Math.min(root.curves.length + root.firstCurve - 1, root.cursorIndex + dy))
      }
      onActivateRequested: root.editing ? root.saveEdit() : root.activateCursor()
      onCloseRequested: root.editing ? root.cancelEdit() : root.close()
      onTextKey: function(text) {
        if (!root.editing && text === "p") root.pasteCurve()
        if (!root.editing && text === "t") root.showHistory = !root.showHistory
        if (!root.editing || !root.editPoint) return
        if (text === "-" || text === "+") root.setAverage(root.editAverage + (text === "-" ? 1 : -1))
        if (text === "[" || text === "]") root.movePoint(root.editIndex, root.editPoint.temp + (text === "]" ? 1 : -1), root.editPoint.speed)
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        anchors.fill: parent
        contentHeight: content.implicitHeight
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: content
          width: parent.width
          spacing: Style.space(14)

          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroActions.implicitHeight)

            Label {
              id: heroIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: root.controlled ? "󰈐" : "󰠝"
              opacity: root.controlled ? 1 : 0.6
              font.pixelSize: Style.font.display
            }
            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: heroActions.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(1)
              Label { width: parent.width; text: root.editing ? root.editName === "" ? strings.t("editing.new") : strings.t("editing").arg(root.editName) : strings.t("title"); font.pixelSize: Style.font.title; font.bold: true }
              Label {
                width: parent.width
                text: "fw-fanctrl"
                color: root.dim
                font.capitalization: Font.AllUppercase
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
              }
            }
            Row {
              id: heroActions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              component Action: Button {
                bordered: true
                enabled: !root.busy
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
              }
              Action {
                visible: root.info !== null && !root.editing
                text: root.showHistory ? strings.t("history.hide") : strings.t("history")
                onClicked: root.showHistory = !root.showHistory
              }
              Action {
                visible: root.controlled && !root.editing && !root.byPower && root.info.strategy !== "" && root.info.strategy !== root.info.defaultStrategy
                text: strings.t("makeDefault")
                onClicked: root.makeDefault()
              }
              Action {
                visible: root.shownCurve !== null && !root.editing
                text: strings.t("edit")
                onClicked: root.startEdit()
              }
              Action {
                visible: root.editing && root.info !== null && Model.canDelete(root.info.config, root.editName)
                text: root.deleteArmed ? strings.t("delete.confirm") : strings.t("delete")
                foreground: root.deleteArmed ? root.urgent : root.foreground
                onClicked: root.deleteEdit()
              }
              Action { visible: root.editing; text: strings.t("cancel"); onClicked: root.cancelEdit() }
              Action { visible: root.editing; text: strings.t("save"); selected: true; enabled: !root.busy && root.editProblem === ""; onClicked: root.saveEdit() }
            }
          }

          Label {
            visible: root.failure !== ""
            width: parent.width
            text: root.failure !== "" ? strings.t(root.failure) : ""
            color: root.urgent
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          PanelSeparator { foreground: root.foreground }

          Column {
            visible: root.loaded && root.info === null
            width: parent.width
            spacing: Style.space(6)
            Label { width: parent.width; wrapMode: Text.WordWrap; text: strings.t("offline") }
            Label { width: parent.width; color: root.dim; text: "systemctl status fw-fanctrl" }
          }

          BorderSurface {
            visible: root.info !== null
            width: parent.width
            implicitHeight: Style.space(root.editing ? 380 : 220)
            height: implicitHeight
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.035)
            borderSpec: Border.none()
            radius: Style.cornerRadius

            // The same quiet dot lattice hyprmoncfg draws behind its displays.
            Canvas {
              anchors.fill: parent
              anchors.margins: Style.space(6)
              property color dotColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.13)
              onDotColorChanged: requestPaint()
              onWidthChanged: requestPaint()
              onHeightChanged: requestPaint()
              onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.fillStyle = dotColor
                var step = Style.space(18)
                var r = Math.max(1, Style.spaceReal(1.1))
                for (var y = step / 2; y < height; y += step)
                  for (var x = step / 2; x < width; x += step)
                    ctx.fillRect(Math.round(x), Math.round(y), r, r)
              }
            }

            Row {
              id: readings
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.margins: Style.space(14)
              spacing: Style.space(28)
              Reading {
                label: root.editing ? strings.t("edit.temp") : strings.t("hottest")
                value: (root.editPoint ? root.whole(root.editPoint.temp) : root.degrees) + " °C"
                tint: root.hot && !root.editing ? root.urgent : root.foreground
              }
              Reading {
                visible: !root.editing && !isNaN(root.cpuTemperature)
                label: strings.t("cpu")
                value: visible ? root.whole(root.cpuTemperature) + " °C" : ""
              }
              Reading {
                label: root.editing ? strings.t("edit.speed") : strings.t("fan")
                value: root.editPoint ? root.whole(root.editPoint.speed) + "%" : root.controlled ? root.whole(root.info.speed) + "%" : strings.t("firmware")
              }
            }

            HistoryGraph {
              visible: root.showHistory && !root.editing
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: readings.bottom
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(8)
              samples: visible ? root.samples : []
              line: root.accent
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              lineWidth: Math.max(2, Style.space(2))
              tempTitle: strings.t("hottest")
              fanTitle: strings.t("fan")
              startLabel: strings.t("history.start").arg(root.whole(10))
              endLabel: strings.t("history.now")
              emptyLabel: strings.t("history.empty")
              tempLabel: function(temp) { return strings.t("axis.temp").arg(root.whole(temp)) }
              speedLabel: function(speed) { return strings.t("axis.speed").arg(root.whole(speed)) }
              readingLabel: function(ago, temp, speed) {
                return strings.t("history.reading").arg(root.whole(Math.floor(ago / 60000)))
                  .arg(Commons.I18n.formatNumber(Math.floor(ago / 1000) % 60).padStart(2, Commons.I18n.formatNumber(0)))
                  .arg(speed === null ? strings.t("reading.firmware").arg(root.whole(temp))
                    : strings.t("reading").arg(root.whole(temp)).arg(root.whole(speed)))
              }
            }

            CurveGraph {
              visible: root.editing || !root.showHistory
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: readings.bottom
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(8)
              inset: Style.space(8)
              filled: true
              axis: true
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              tempLabel: function(temp) { return strings.t("axis.temp").arg(root.whole(temp)) }
              speedLabel: function(speed) { return strings.t("axis.speed").arg(root.whole(speed)) }
              readingLabel: function(temp, speed) { return strings.t("reading").arg(root.whole(temp)).arg(root.whole(speed)) }
              lineWidth: Math.max(2, Style.space(2))
              opacity: root.controlled || root.editing ? 1 : 0.4
              line: root.accent
              foreground: root.foreground
              editing: root.editing
              selected: root.editIndex
              onPicked: function(index) { root.editIndex = index }
              onMoved: function(index, temp, speed) { root.movePoint(index, temp, speed) }
              onAdded: function(temp, speed) { root.addPoint(temp, speed) }
              onRemoved: function(index) { root.removePoint(index) }
              curve: root.editing ? root.editPoints : root.shownCurve ? root.shownCurve.points : []
              preview: root.cursorCurve && root.cursorCurve.name !== root.shownName ? root.cursorCurve.points : []
              temperature: root.shownRuns && !root.editing ? root.info.temperature : -1
              speed: root.info ? root.info.speed : 0
            }
          }

          Column {
            visible: root.editing
            width: parent.width
            spacing: Style.space(4)
            Item {
              width: parent.width
              implicitHeight: reactionTitle.implicitHeight
              Label { id: reactionTitle; anchors.left: parent.left; text: strings.t("reaction"); font.bold: true }
              Label { anchors.right: parent.right; text: strings.t("reaction.value").arg(root.whole(root.editAverage)); color: root.dim }
            }
            // Calm on the left, so the value runs backwards.
            PanelSlider {
              width: parent.width
              bar: root.bar
              integer: true
              minimum: -Model.CALMEST
              maximum: -Model.FASTEST
              value: -Math.max(Model.FASTEST, Math.min(Model.CALMEST, root.editAverage))
              onMoved: function(value) { root.setAverage(-value) }
            }
            Item {
              width: parent.width
              implicitHeight: calm.implicitHeight
              Label { id: calm; anchors.left: parent.left; text: strings.t("reaction.calm"); color: root.dim; font.pixelSize: Style.font.caption }
              Label { anchors.right: parent.right; text: strings.t("reaction.fast"); color: root.dim; font.pixelSize: Style.font.caption }
            }
            Label {
              width: parent.width
              topPadding: Style.space(4)
              wrapMode: Text.WordWrap
              color: root.dim
              font.pixelSize: Style.font.bodySmall
              text: strings.t("reaction.hint").arg(root.whole(root.editAverage))
            }
          }

          Column {
            visible: root.editing
            width: parent.width
            spacing: Style.space(6)
            Label { width: parent.width; wrapMode: Text.WordWrap; color: root.dim; font.pixelSize: Style.font.bodySmall; text: strings.t("edit.hint") }
            Item {
              width: parent.width
              implicitHeight: nameField.implicitHeight + Style.space(6)
              Label {
                id: nameLabel
                anchors.left: parent.left
                anchors.verticalCenter: nameField.verticalCenter
                text: strings.t("name")
                font.bold: true
              }
              TextField {
                id: nameField
                anchors.left: nameLabel.right
                anchors.leftMargin: Style.space(12)
                anchors.right: copyButton.left
                anchors.rightMargin: Style.space(8)
                anchors.bottom: parent.bottom
                maximumLength: 40
                foreground: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                onTextEdited: { root.deleteArmed = false; root.editTarget = Model.cleanName(text) }
                onAccepted: root.saveEdit()
                // Leaves the field first; the panel's own keys work again after that.
                Keys.onPressed: function(event) {
                  if (event.key !== Qt.Key_Escape && event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab) return
                  keyCatcher.forceActiveFocus()
                  event.accepted = true
                }
              }
              Button {
                id: copyButton
                anchors.right: parent.right
                anchors.verticalCenter: nameField.verticalCenter
                bordered: true
                enabled: root.editProblem === ""
                text: copied.running ? strings.t("copied") : strings.t("copy")
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                onClicked: root.copyCurve()
              }
            }
            Label {
              readonly property string note: root.editProblem !== "" ? strings.t(root.editProblem)
                : root.editName === "" ? strings.t("edit.pasted")
                : Model.isStock(root.editName) ? strings.t("edit.savesAs").arg(root.editTarget)
                : root.editTarget !== root.editName ? strings.t("edit.renames").arg(root.editName).arg(root.editTarget) : ""
              visible: note !== ""
              width: parent.width
              wrapMode: Text.WordWrap
              color: root.editProblem !== "" ? root.urgent : root.dim
              font.pixelSize: Style.font.bodySmall
              text: note
            }
          }

          PanelSeparator { visible: root.info !== null && !root.editing; foreground: root.foreground }

          Column {
            visible: root.info !== null && !root.editing
            width: parent.width
            spacing: Style.space(6)
            PanelSectionHeader { text: strings.t("management"); font.capitalization: Font.AllUppercase; foreground: root.foreground; fontFamily: root.fontFamily }
            Toggle {
              width: parent.width
              label: strings.t("managed")
              description: root.controlled ? strings.t("managed.on") : strings.t("managed.off")
              checked: root.controlled
              hasCursor: root.cursorIndex === 0
              foreground: root.foreground
              fontFamily: root.fontFamily
              onHovered: function(isHovered) { root.cursorIndex = isHovered ? 0 : -1 }
              onClicked: root.toggleManaged()
            }
            Toggle {
              width: parent.width
              enabled: root.controlled
              opacity: enabled ? 1 : 0.5
              label: strings.t("power")
              description: root.byPower
                ? strings.t("power.on").arg(root.info.defaultStrategy).arg(root.info.batteryStrategy)
                : strings.t("power.off")
              checked: root.byPower
              hasCursor: root.cursorIndex === 1
              foreground: root.foreground
              fontFamily: root.fontFamily
              onHovered: function(isHovered) { root.cursorIndex = isHovered ? 1 : -1 }
              onClicked: root.togglePower()
            }
            Toggle {
              width: parent.width
              enabled: root.controlled
              opacity: enabled ? 1 : 0.5
              label: strings.t("boost")
              description: root.boostEnd !== "" ? strings.t("boost.on").arg(root.boostEnd).arg(root.info.strategy)
                : strings.t("boost.off").arg(root.whole(Model.BOOST_TIME / 60000))
              checked: root.boosting
              hasCursor: root.cursorIndex === 2
              foreground: root.foreground
              fontFamily: root.fontFamily
              onHovered: function(isHovered) { root.cursorIndex = isHovered ? 2 : -1 }
              onClicked: root.toggleBoost()
            }
          }

          PanelSeparator { visible: root.info !== null && !root.editing; foreground: root.foreground }

          Column {
            visible: root.info !== null && !root.editing
            width: parent.width
            spacing: Style.space(2)

            Item {
              width: parent.width
              implicitHeight: curvesHeader.implicitHeight + Style.space(4)
              PanelSectionHeader {
                id: curvesHeader
                anchors.left: parent.left
                text: strings.t("curves")
                font.capitalization: Font.AllUppercase
                foreground: root.foreground
                fontFamily: root.fontFamily
              }
              Label {
                anchors.right: parent.right
                anchors.rightMargin: Style.space(12)
                text: strings.t("curves.at").arg(root.degrees)
                color: root.dim
                font.pixelSize: Style.font.caption
              }
            }

            Item {
              visible: root.byPower
              width: parent.width
              implicitHeight: sources.implicitHeight + Style.space(8)
              ButtonGroup {
                id: sources
                options: [
                  { value: "plugged", label: strings.t("power.plugged") },
                  { value: "battery", label: strings.t("power.battery") }
                ]
                value: root.showBattery ? "battery" : "plugged"
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                onChanged: function(value) { root.showBattery = value === "battery" }
              }
            }

            // Rows are kept by count, so a refresh does not rebuild them under the pointer.
            Repeater {
              model: root.curves.length

              CursorSurface {
                id: row
                required property int index
                readonly property var entry: root.curves[index] || ({ name: "", points: [], average: 0 })
                readonly property bool isCurrent: root.controlled && root.shownName === entry.name
                readonly property var fullAt: Model.fullSpeedAt(entry.points)
                readonly property string summary: strings.t("curve.timed")
                  .arg(fullAt === null ? strings.t("curve.gentle") : strings.t("curve.full").arg(root.whole(fullAt)))
                  .arg(root.whole(entry.average))

                width: parent.width
                implicitHeight: Style.space(46)
                height: implicitHeight
                foreground: root.foreground
                current: isCurrent
                hasCursor: root.cursorIndex === index + root.firstCurve

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.cursorIndex = row.index + root.firstCurve
                  onExited: if (root.cursorIndex === row.index + root.firstCurve) root.cursorIndex = -1
                  onClicked: root.selectCurve(row.entry.name)
                }

                Rectangle {
                  id: thumb
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(56)
                  height: Style.space(34)
                  radius: Math.min(Style.cornerRadius, Style.space(4))
                  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
                  CurveGraph {
                    anchors.fill: parent
                    curve: row.entry.points
                    line: row.isCurrent ? root.accent : root.dim
                    foreground: root.foreground
                  }
                }

                Column {
                  anchors.left: thumb.right
                  anchors.leftMargin: Style.space(12)
                  anchors.right: percent.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(2)
                  Label {
                    width: parent.width
                    text: !root.byPower && row.entry.name === root.info?.defaultStrategy ? strings.t("curve.isDefault").arg(row.entry.name) : row.entry.name
                    font.bold: true
                  }
                  Label {
                    width: parent.width
                    text: !row.isCurrent ? row.summary
                      : strings.t(root.shownRuns ? "curve.current" : "curve.assigned").arg(row.summary)
                    color: root.dim
                    font.pixelSize: Style.font.caption
                  }
                }

                Label {
                  id: percent
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.info ? root.whole(Model.speedAt(row.entry.points, root.info.temperature)) + "%" : ""
                  color: row.isCurrent ? root.accent : root.dim
                  font.bold: row.isCurrent
                }
              }
            }
            Item {
              width: parent.width
              implicitHeight: pasteButton.implicitHeight + Style.space(8)
              Button {
                id: pasteButton
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                bordered: true
                enabled: !root.busy
                text: strings.t("paste")
                foreground: root.foreground
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                onClicked: root.pasteCurve()
              }
            }
          }
        }
      }
    }
  }
}
