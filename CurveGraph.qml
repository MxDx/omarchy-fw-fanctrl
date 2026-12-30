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
  // Room for the axis labels, which only the stage shows.
  property bool axis: false
  property string fontFamily: ""
  property real fontSize: 10
  property var tempLabel: function(temp) { return temp + "°" }
  property var speedLabel: function(speed) { return speed + "%" }
  property var readingLabel: function(temp, speed) { return temp + "° " + speed + "%" }
  readonly property real insetLeft: axis ? inset + Style.space(30) : inset
  readonly property real insetBottom: axis ? inset + Style.space(16) : inset
  readonly property real plotWidth: width - insetLeft - inset
  readonly property real plotHeight: height - inset - insetBottom
  // What the pointer reads off the curve, or null.
  readonly property var reading: axis && hover.hovered && !mouse.pressed && curve.length > 0
    ? Model.readAt(curve, tempAt(hover.point.position.x), 1.2) : null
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

  function px(t) { return insetLeft + (Math.max(Model.LOW, Math.min(Model.HIGH, t)) - Model.LOW) / (Model.HIGH - Model.LOW) * plotWidth }
  function py(s) { return inset + (1 - s / 100) * plotHeight }
  function tempAt(x) { return Model.LOW + (x - insetLeft) / Math.max(1, plotWidth) * (Model.HIGH - Model.LOW) }
  function speedAtY(y) { return (1 - (y - inset) / Math.max(1, plotHeight)) * 100 }

  function hit(x, y) {
    var best = -1, reach = Style.space(16)
    for (var i = 0; i < curve.length; i++) {
      var d = Math.hypot(px(curve[i].temp) - x, py(curve[i].speed) - y)
      if (d <= reach) { best = i; reach = d }
    }
    return best
  }

  HoverHandler { id: hover; enabled: root.axis }

  component AxisLabel: Text {
    textFormat: Text.PlainText
    color: root.foreground
    opacity: 0.55
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
  }
  Repeater {
    model: root.axis ? [40, 60, 80, 100] : []
    AxisLabel {
      required property int modelData
      text: root.tempLabel(modelData)
      x: Math.min(root.width - width, root.px(modelData) - width / 2)
      y: root.height - height
    }
  }
  Repeater {
    model: root.axis ? [0, 50, 100] : []
    AxisLabel {
      required property int modelData
      text: root.speedLabel(modelData)
      x: root.insetLeft - width - Style.space(6)
      y: root.py(modelData) - height / 2
    }
  }

  Rectangle {
    visible: root.reading !== null
    x: root.reading ? Math.round(root.px(root.reading.temp)) : 0
    y: root.inset
    width: 1
    height: root.plotHeight
    color: root.line
    opacity: 0.6
  }
  Rectangle {
    visible: root.reading !== null
    width: Style.space(10)
    height: width
    radius: width / 2
    x: root.reading ? root.px(root.reading.temp) - width / 2 : 0
    y: root.reading ? root.py(root.reading.speed) - height / 2 : 0
    color: Commons.Color.background
    border.color: root.line
    border.width: Math.max(2, Style.space(2))
  }
  Rectangle {
    id: bubble
    objectName: "bubble"
    readonly property real above: root.reading ? root.py(root.reading.speed) - height - Style.space(12) : 0
    visible: root.reading !== null
    z: 2
    width: bubbleText.implicitWidth + Style.space(16)
    height: bubbleText.implicitHeight + Style.space(8)
    x: root.reading ? Math.max(0, Math.min(root.width - width, root.px(root.reading.temp) - width / 2)) : 0
    // Below the curve when there is no room above it.
    y: above >= 0 ? above : above + height + Style.space(24)
    radius: Style.space(4)
    color: Commons.Color.background
    border.color: root.line
    border.width: 1
    Text {
      id: bubbleText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.reading ? root.readingLabel(root.reading.temp, root.reading.speed) : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: true
    }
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
    var w = plotWidth, h = plotHeight
    if (w <= 0 || h <= 0) return
    function trace(points) {
      ctx.beginPath()
      ctx.moveTo(px(Model.LOW), py(Model.speedAt(points, Model.LOW)))
      for (var i = 0; i < points.length; i++)
        if (points[i].temp > Model.LOW && points[i].temp < Model.HIGH) ctx.lineTo(px(points[i].temp), py(points[i].speed))
      ctx.lineTo(px(Model.HIGH), py(Model.speedAt(points, Model.HIGH)))
    }
    if (axis) {
      ctx.strokeStyle = Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
      ctx.lineWidth = 1
      for (var g = 0; g <= 100; g += 50) {
        ctx.beginPath()
        ctx.moveTo(insetLeft, py(g))
        ctx.lineTo(insetLeft + w, py(g))
        ctx.stroke()
      }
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
    if (axis && !editing) {
      // The points the curve turns at.
      ctx.fillStyle = line
      for (var k = 0; k < curve.length; k++) {
        if (curve[k].temp <= Model.LOW || curve[k].temp > Model.HIGH) continue
        ctx.beginPath()
        ctx.arc(px(curve[k].temp), py(curve[k].speed), Style.space(3), 0, Math.PI * 2)
        ctx.fill()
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
