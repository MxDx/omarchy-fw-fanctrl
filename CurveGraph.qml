import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Fan % over temperature. Small ones are row thumbnails; the stage adds the
// filled area, a dashed preview of another curve, and the current reading.
Canvas {
  id: root

  property var curve: []
  property var preview: []
  property real temperature: -1
  property real speed: 0
  property bool filled: false
  // Editing: points get handles, and the mouse reports what it did to them.
  property bool editing: false
  property int selected: -1
  signal picked(int index)
  signal moved(int index, real temp, real speed)
  signal added(real temp, real speed)
  signal removed(int index)
  property color line: Commons.Color.accent
  property color foreground: Commons.Color.popups.text
  property real inset: Style.space(4)
  property real lineWidth: Math.max(1.5, Style.spaceReal(1.5))

  onCurveChanged: requestPaint()
  onPreviewChanged: requestPaint()
  onTemperatureChanged: requestPaint()
  onSpeedChanged: requestPaint()
  onLineChanged: requestPaint()
  onForegroundChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onEditingChanged: requestPaint()
  onSelectedChanged: requestPaint()

  function px(t) { return inset + (Math.max(Model.LOW, Math.min(Model.HIGH, t)) - Model.LOW) / (Model.HIGH - Model.LOW) * (width - inset * 2) }
  function py(s) { return inset + (1 - s / 100) * (height - inset * 2) }
  function tempAt(x) { return Model.LOW + (x - inset) / Math.max(1, width - inset * 2) * (Model.HIGH - Model.LOW) }
  function speedAtY(y) { return (1 - (y - inset) / Math.max(1, height - inset * 2)) * 100 }

  function hit(x, y) {
    var best = -1, reach = Style.space(16)
    for (var i = 0; i < curve.length; i++) {
      var d = Math.hypot(px(curve[i].temp) - x, py(curve[i].speed) - y)
      if (d <= reach) { best = i; reach = d }
    }
    return best
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.editing
    visible: root.editing
    preventStealing: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: pressed && held >= 0 ? Qt.ClosedHandCursor : Qt.CrossCursor
    property int held: -1
    onPressed: function(event) {
      var index = root.hit(event.x, event.y)
      held = event.button === Qt.LeftButton ? index : -1
      if (index < 0) return
      if (event.button === Qt.RightButton) root.removed(index)
      else root.picked(index)
    }
    onPositionChanged: function(event) {
      if (held >= 0) root.moved(held, root.tempAt(event.x), root.speedAtY(event.y))
    }
    onReleased: held = -1
    onCanceled: held = -1
    onDoubleClicked: function(event) {
      if (event.button === Qt.LeftButton && root.hit(event.x, event.y) < 0)
        root.added(root.tempAt(event.x), root.speedAtY(event.y))
    }
  }

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var w = width - inset * 2, h = height - inset * 2
    if (w <= 0 || h <= 0) return
    function trace(points) {
      ctx.beginPath()
      ctx.moveTo(px(Model.LOW), py(Model.speedAt(points, Model.LOW)))
      for (var i = 0; i < points.length; i++)
        if (points[i].temp > Model.LOW && points[i].temp < Model.HIGH) ctx.lineTo(px(points[i].temp), py(points[i].speed))
      ctx.lineTo(px(Model.HIGH), py(Model.speedAt(points, Model.HIGH)))
    }
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    if (curve.length > 0) {
      if (filled) {
        trace(curve)
        ctx.lineTo(px(Model.HIGH), inset + h)
        ctx.lineTo(px(Model.LOW), inset + h)
        ctx.closePath()
        var shade = ctx.createLinearGradient(0, inset, 0, inset + h)
        shade.addColorStop(0, Qt.rgba(line.r, line.g, line.b, 0.30))
        shade.addColorStop(1, Qt.rgba(line.r, line.g, line.b, 0.04))
        ctx.fillStyle = shade
        ctx.fill()
      }
      ctx.strokeStyle = line
      ctx.lineWidth = lineWidth
      trace(curve)
      ctx.stroke()
    }
    if (preview.length > 0) {
      // Drawn by hand: Canvas has no dependable dashed line.
      ctx.strokeStyle = Qt.rgba(foreground.r, foreground.g, foreground.b, 0.75)
      ctx.lineWidth = lineWidth
      for (var t = Model.LOW; t < Model.HIGH; t += 2) {
        ctx.beginPath()
        ctx.moveTo(px(t), py(Model.speedAt(preview, t)))
        ctx.lineTo(px(t + 1), py(Model.speedAt(preview, t + 1)))
        ctx.stroke()
      }
    }
    if (editing) {
      for (var n = 0; n < curve.length; n++) {
        ctx.beginPath()
        ctx.arc(px(curve[n].temp), py(curve[n].speed), Style.space(n === selected ? 7 : 5), 0, Math.PI * 2)
        ctx.fillStyle = n === selected ? line : Commons.Color.background
        ctx.fill()
        ctx.strokeStyle = line
        ctx.lineWidth = lineWidth
        ctx.stroke()
      }
    }
    if (temperature >= 0) {
      ctx.strokeStyle = Qt.rgba(foreground.r, foreground.g, foreground.b, 0.25)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(px(temperature), inset)
      ctx.lineTo(px(temperature), inset + h)
      ctx.stroke()
      ctx.fillStyle = foreground
      ctx.beginPath()
      ctx.arc(px(temperature), py(speed), Style.space(4), 0, Math.PI * 2)
      ctx.fill()
    }
  }
}
