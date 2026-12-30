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

  // The panel opens as a short list of modes; expanded, it has pages.
  property bool expanded: false
  property string page: "curves"
  readonly property var pages: ["curves", "defaults", "history"]
  readonly property bool editorShown: editing && expanded && page === "curves"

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
  // Set while the name field has the keyboard.
  property bool typing: false
  readonly property bool copied: copiedTimer.running
  // Keyboard/hover row. In the list of modes: one per mode, then the boost
  // switch. On the defaults page: the power switch, one per curve, then alerts.
  property int cursorIndex: -1
  // The column the cursor is in on the defaults page.
  property bool batteryColumn: false

  readonly property var curves: info ? info.curves : []
  readonly property bool controlled: info !== null && info.controlled
  readonly property bool hot: info !== null && info.temperature >= Model.HOT
  readonly property var modes: Model.modes(info)
  readonly property bool onBattery: UPower.onBattery
  // Whether the battery has a default of its own. fw-fanctrl does the switching,
  // so it goes on working without the bar.
  readonly property bool separate: info !== null && info.batteryStrategy !== ""
  readonly property var runningCurve: info ? Model.find(curves, info.strategy) : null
  readonly property var automaticCurve: !info ? null
    : Model.find(curves, separate && onBattery ? info.batteryStrategy : info.defaultStrategy)
  readonly property string defaultsSummary: !info ? ""
    : separate ? tr("mode.auto.power").arg(info.defaultStrategy).arg(info.batteryStrategy) : tr("mode.auto.one").arg(info.defaultStrategy)
  // The curve under the cursor in the list, drawn over the running one.
  readonly property var previewCurve: {
    var mode = page === "curves" || !expanded ? modes[cursorIndex] : null
    var curve = !mode ? null : mode.kind === "auto" ? automaticCurve : Model.find(curves, mode.name)
    return curve && runningCurve && curve.name !== runningCurve.name ? curve : null
  }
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

  function tr(key) { return strings.t(key) }
  function tempLabel(temp) { return tr("axis.temp").arg(whole(temp)) }
  function speedLabel(speed) { return tr("axis.speed").arg(whole(speed)) }
  function readingLabel(temp, speed) { return tr("reading").arg(whole(temp)).arg(whole(speed)) }
  function historyLabel(ago, temp, speed) {
    var seconds = Commons.I18n.formatNumber(Math.floor(ago / 1000) % 60).padStart(2, Commons.I18n.formatNumber(0))
    return tr("history.reading").arg(whole(Math.floor(ago / 60000))).arg(seconds)
      .arg(speed === null ? tr("reading.firmware").arg(whole(temp)) : readingLabel(temp, speed))
  }
  function summary(curve) {
    if (!curve) return ""
    var full = Model.fullSpeedAt(curve.points)
    return tr("curve.timed").arg(full === null ? tr("curve.gentle") : tr("curve.full").arg(whole(full))).arg(whole(curve.average))
  }
  function focusKeys() { keyCatcher.forceActiveFocus() }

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

  function chooseMode(mode) {
    if (!info || editing) return
    if (mode.kind === "auto") run(resumed([["reset"]]))
    else if (mode.kind === "curve") run(resumed([["use", mode.name]]))
    else if (controlled) run([["pause"]])
  }

  // The defaults leave the current mode as it is: only Automatic follows them.
  function setDefault(battery, name) {
    changeConfig(function(config) { return Model.withSource(config, battery, name) }, [])
  }

  // Starts with the same curve for both; turning it off keeps the plugged in one.
  function toggleSeparate() {
    if (!info) return
    var on = !separate
    changeConfig(function(config) {
      var name = config.defaultStrategy
      return on ? Model.withPower(config, name, name) : Model.withDefault(config, name)
    }, [])
  }

  function toggleAlerts() {
    var entry = { id: moduleName }
    for (var key in settings) if (key !== "id") entry[key] = settings[key]
    entry.alerts = !alerts
    settings = entry
    if (hostWidget && "settings" in hostWidget) hostWidget.settings = entry
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function") bar.shell.updateEntryInline(moduleName, entry)
  }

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

  function startEdit(name) {
    var curve = Model.find(curves, name)
    if (!curve || busy || editing) return
    beginEdit(name, Model.saveName(name, info.config), Model.draft(curve.points), curve.average)
  }

  function beginEdit(from, target, points, average) {
    editName = from
    editTarget = target
    editPoints = points
    editIndex = Math.max(0, points.length - 2)
    editAverage = average
    editTimed = from === ""
    deleteArmed = false
    copiedTimer.stop()
    failure = ""
    cursorIndex = -1
    expanded = true
    page = "curves"
    editing = true
  }

  function cancelEdit() {
    editing = false
    editName = ""
    editTarget = ""
    editPoints = []
    editIndex = 0
    deleteArmed = false
    if (typing) focusKeys()
  }

  function copyCurve() {
    if (!editing || editProblem !== "") return
    Quickshell.execDetached(["wl-copy", "--", Model.shareText(editTarget, editPoints, editAverage)])
    copiedTimer.restart()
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
    var average = editTimed ? editAverage : null
    var use = Model.usedOnceSaved(info, source)
    cancelEdit()
    changeConfig(function(config) {
      return Model.withCurve(config, source, name, points, average)
    }, use ? resumed([["use", name]]) : [])
  }

  function deleteEdit() {
    if (!deleteArmed) { deleteArmed = true; return }
    var name = editName
    cancelEdit()
    changeConfig(function(config) { return Model.withoutCurve(config, name) }, [])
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

  readonly property int rowCount: expanded && page === "history" ? 0
    : expanded && page === "defaults" ? curves.length + 2 : modes.length + 1

  function moveCursor(dx, dy) {
    if (editorShown) {
      // Left/right walk the points, up/down change the fan speed.
      if (dx !== 0) editIndex = Math.max(0, Math.min(editPoints.length - 1, editIndex + dx))
      else if (editPoint) movePoint(editIndex, editPoint.temp, editPoint.speed - dy)
    } else if (dx !== 0) {
      if (expanded && page === "defaults" && separate) batteryColumn = dx > 0
    } else if (info && rowCount > 0) cursorIndex = Math.max(0, Math.min(rowCount - 1, cursorIndex + dy))
  }

  function activateCursor() {
    if (editorShown) { saveEdit(); return }
    if (cursorIndex < 0 || cursorIndex >= rowCount) return
    if (expanded && page === "defaults") {
      if (cursorIndex === 0) toggleSeparate()
      else if (cursorIndex === rowCount - 1) toggleAlerts()
      else setDefault(batteryColumn && separate, curves[cursorIndex - 1].name)
    } else if (cursorIndex === modes.length) toggleBoost()
    else chooseMode(modes[cursorIndex])
  }

  function typed(text) {
    if (editorShown) {
      if (!editPoint) return
      if (text === "-" || text === "+") setAverage(editAverage + (text === "-" ? 1 : -1))
      if (text === "[" || text === "]") movePoint(editIndex, editPoint.temp + (text === "]" ? 1 : -1), editPoint.speed)
      return
    }
    if (text === "p") pasteCurve()
    if (text === "e" && !editing) expanded = !expanded
    if (expanded && pages[Number(text) - 1]) page = pages[Number(text) - 1]
  }

  onPageChanged: cursorIndex = -1
  onExpandedChanged: cursorIndex = -1
  onOpenedChanged: {
    cancelEdit()
    expanded = false
    page = "curves"
    batteryColumn = false
    cursorIndex = -1
    if (opened) { failure = ""; poll() }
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

  Timer { id: copiedTimer; interval: 2000 }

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

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(root.expanded ? 900 : 430))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.typing
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.editorShown ? root.cancelEdit() : root.close()
      onTextKey: function(text) { root.typed(text) }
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
            visible: !root.expanded
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, expandButton.implicitHeight)
            FanLabel {
              id: heroIcon
              host: root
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
              anchors.right: expandButton.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(1)
              FanLabel { host: root; width: parent.width; text: root.tr("title"); font.pixelSize: Style.font.title; font.bold: true }
              FanLabel {
                host: root
                width: parent.width
                text: "fw-fanctrl"
                color: root.dim
                font.capitalization: Font.AllUppercase
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
              }
            }
            FanButton {
              id: expandButton
              host: root
              visible: root.info !== null
              enabled: true
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.tr("expand")
              iconText: "󰊓"
              onClicked: root.expanded = true
            }
          }

          Item {
            visible: root.expanded
            width: parent.width
            implicitHeight: Style.space(30)
            Row {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              Repeater {
                model: root.pages
                Button {
                  required property string modelData
                  required property int index
                  text: root.whole(index + 1) + "  " + root.tr("page." + modelData)
                  selected: root.page === modelData
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  fontSize: Style.font.body
                  horizontalPadding: Style.space(7)
                  verticalPadding: Style.space(3)
                  onClicked: root.page = modelData
                }
              }
            }
            FanButton {
              host: root
              // Compact has no editor, so finish or cancel the edit first.
              enabled: !root.editing
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.tr("compact")
              onClicked: root.expanded = false
            }
          }

          PanelSeparator { foreground: root.foreground }

          FanLabel {
            host: root
            visible: root.failure !== ""
            width: parent.width
            text: root.failure !== "" ? root.tr(root.failure) : ""
            color: root.urgent
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          Column {
            visible: root.loaded && root.info === null
            width: parent.width
            spacing: Style.space(6)
            FanLabel { host: root; width: parent.width; wrapMode: Text.WordWrap; text: root.tr("offline") }
            FanLabel { host: root; width: parent.width; color: root.dim; text: "systemctl status fw-fanctrl" }
          }

          Column {
            visible: !root.expanded && root.info !== null
            width: parent.width
            spacing: Style.space(14)
            CurveStage { host: root; width: parent.width; implicitHeight: Style.space(200) }
            ModeList { host: root; width: parent.width }
            BoostToggle { host: root; width: parent.width }
          }

          Row {
            id: curvesPage
            visible: root.expanded && root.page === "curves" && root.info !== null
            width: parent.width
            spacing: Style.space(20)
            Column {
              id: modeColumn
              width: Style.space(390)
              spacing: Style.space(14)
              ModeList { host: root; width: parent.width; editable: true; enabled: !root.editing; opacity: enabled ? 1 : 0.4 }
              BoostToggle { host: root; width: parent.width }
            }
            Column {
              width: parent.width - modeColumn.width - parent.spacing
              spacing: Style.space(12)
              Item {
                id: stageHeader
                width: parent.width
                implicitHeight: Math.max(stageTitle.implicitHeight, stageActions.implicitHeight)
                FanLabel {
                  id: stageTitle
                  host: root
                  anchors.left: parent.left
                  anchors.right: stageActions.left
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  font.pixelSize: Style.font.title
                  font.bold: true
                  text: !root.editing ? (root.controlled && root.runningCurve ? root.runningCurve.name : root.tr("mode.builtin"))
                    : root.editName === "" ? root.tr("editing.new") : root.tr("editing").arg(root.editName)
                }
                Row {
                  id: stageActions
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)
                  FanButton { host: root; visible: !root.editing; text: root.tr("paste"); onClicked: root.pasteCurve() }
                  FanButton { host: root; visible: !root.editing && root.runningCurve !== null; text: root.tr("edit"); onClicked: root.startEdit(root.runningCurve.name) }
                  FanButton {
                    host: root
                    visible: root.editing && root.info !== null && Model.canDelete(root.info.config, root.editName)
                    text: root.tr(root.deleteArmed ? "delete.confirm" : "delete")
                    foreground: root.deleteArmed ? root.urgent : root.foreground
                    onClicked: root.deleteEdit()
                  }
                  FanButton { host: root; visible: root.editing; text: root.tr("cancel"); onClicked: root.cancelEdit() }
                  FanButton { host: root; visible: root.editing; text: root.tr("save"); selected: true; enabled: !root.busy && root.editProblem === ""; onClicked: root.saveEdit() }
                }
              }
              CurveStage {
                host: root
                editing: root.editing
                width: parent.width
                // Ends level with the list beside it, unless that is too short to draw in.
                implicitHeight: Math.max(Style.space(280), modeColumn.implicitHeight - stageHeader.implicitHeight - parent.spacing
                  - (root.editing ? editor.implicitHeight + parent.spacing : 0))
              }
              CurveEditor { id: editor; host: root; visible: root.editing; width: parent.width }
            }
          }

          DefaultsPage { host: root; visible: root.expanded && root.page === "defaults" && root.info !== null; width: parent.width }
          HistoryPage { host: root; visible: root.expanded && root.page === "history" && root.info !== null; width: parent.width }
        }
      }
    }
  }
}
