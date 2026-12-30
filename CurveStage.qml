import QtQuick
import qs.Commons

// The running curve with its live marker, or the curve being edited.
Stage {
  id: root
  property bool editing: false

  Readings {
    id: readings
    host: root.host
    editing: root.editing
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.margins: Style.space(14)
  }
  CurveGraph {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: readings.bottom
    anchors.bottom: parent.bottom
    anchors.margins: Style.space(8)
    inset: Style.space(8)
    filled: true
    axis: true
    fontFamily: root.host.fontFamily
    fontSize: Style.font.caption
    tempLabel: root.host.tempLabel
    speedLabel: root.host.speedLabel
    readingLabel: root.host.readingLabel
    lineWidth: Math.max(2, Style.space(2))
    opacity: root.host.controlled || root.editing ? 1 : 0.4
    line: root.host.accent
    foreground: root.host.foreground
    editing: root.editing
    selected: root.host.editIndex
    onPicked: function(index) { root.host.editIndex = index }
    onMoved: function(index, temp, speed) { root.host.movePoint(index, temp, speed) }
    onAdded: function(temp, speed) { root.host.addPoint(temp, speed) }
    onRemoved: function(index) { root.host.removePoint(index) }
    curve: root.editing ? root.host.editPoints : root.host.runningCurve ? root.host.runningCurve.points : []
    preview: !root.editing && root.host.previewCurve ? root.host.previewCurve.points : []
    temperature: root.host.controlled && !root.host.boosting && !root.editing ? root.host.info.temperature : -1
    speed: root.host.info ? root.host.info.speed : 0
  }
}
