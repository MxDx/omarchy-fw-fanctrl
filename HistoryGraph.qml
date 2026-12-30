import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The last ten minutes: temperature above, fan speed below. Two graphs on one
// timeline, since degrees and percent do not share a scale.
Item {
  id: root

  property var samples: []
  property color line: Commons.Color.accent
  property color foreground: Commons.Color.popups.text
  property string fontFamily: ""
  property real fontSize: 10
  property real lineWidth: 2
  property string tempTitle: ""
  property string fanTitle: ""
  property string startLabel: ""
  property string endLabel: ""
  property string emptyLabel: ""
  property var tempLabel: function(temp) { return temp + "°" }
  property var speedLabel: function(speed) { return speed + "%" }
  property var readingLabel: function(ago, temp, speed) { return temp + "° " + speed + "%" }

  readonly property real plotLeft: Style.space(38)
  readonly property real plotWidth: width - plotLeft - Style.space(8)
  readonly property real now: samples.length > 0 ? samples[samples.length - 1].time : 0
  // The sample nearest the pointer, or null.
  readonly property var reading: hover.hovered && samples.length > 1
    ? Model.sampleAt(samples, now - (1 - (hover.point.position.x - plotLeft) / Math.max(1, plotWidth)) * Model.HISTORY) : null

  function px(time) { return plotLeft + (1 - (now - time) / Model.HISTORY) * plotWidth }

  HoverHandler { id: hover }

  component Note: Text {
    textFormat: Text.PlainText
    color: root.foreground
    opacity: 0.55
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
  }

  component Strip: Item {
    id: strip
    property string title: ""
    property string field: ""
    property real low: 0
    property real high: 100
    property var label: root.speedLabel
    readonly property real plotTop: heading.height + Style.space(4)
    function py(value) { return plotTop + (1 - (Math.max(low, Math.min(high, value)) - low) / (high - low)) * (height - plotTop - 1) }

    Note { id: heading; x: root.plotLeft; text: strip.title; opacity: 0.8 }
    Repeater {
      model: [strip.low, strip.high]
      Note {
        required property real modelData
        text: strip.label(modelData)
        x: root.plotLeft - width - Style.space(6)
        y: strip.py(modelData) - height / 2
      }
    }
    Canvas {
      id: canvas
      anchors.fill: parent
      Connections {
        target: root
        function onSamplesChanged() { canvas.requestPaint() }
        function onLineChanged() { canvas.requestPaint() }
        function onForegroundChanged() { canvas.requestPaint() }
      }
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        ctx.lineWidth = 1
        ctx.strokeStyle = Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
        var guides = [strip.low, strip.high]
        for (var g = 0; g < guides.length; g++) {
          ctx.beginPath()
          ctx.moveTo(root.plotLeft, strip.py(guides[g]))
          ctx.lineTo(root.plotLeft + root.plotWidth, strip.py(guides[g]))
          ctx.stroke()
        }
        ctx.strokeStyle = root.line
        ctx.lineWidth = root.lineWidth
        ctx.lineJoin = "round"
        ctx.lineCap = "round"
        var runs = Model.historyRuns(root.samples, strip.field)
        for (var r = 0; r < runs.length; r++) {
          ctx.beginPath()
          for (var i = 0; i < runs[r].length; i++) {
            var x = root.px(runs[r][i].time), y = strip.py(runs[r][i][strip.field])
            if (i === 0) ctx.moveTo(x, y)
            else ctx.lineTo(x, y)
          }
          ctx.stroke()
        }
      }
    }
    Rectangle {
      visible: root.reading !== null && root.reading[strip.field] !== null
      width: Style.space(8)
      height: width
      radius: width / 2
      x: visible ? root.px(root.reading.time) - width / 2 : 0
      y: visible ? strip.py(root.reading[strip.field]) - height / 2 : 0
      color: Commons.Color.background
      border.color: root.line
      border.width: Math.max(2, Style.space(2))
    }
  }

  Strip {
    id: tempStrip
    width: parent.width
    height: (parent.height - axis.height) / 2 - Style.space(6)
    title: root.tempTitle
    field: "temp"
    low: Model.LOW
    high: Model.HIGH
    label: root.tempLabel
  }
  Strip {
    y: tempStrip.height + Style.space(8)
    width: parent.width
    height: tempStrip.height
    title: root.fanTitle
    field: "speed"
  }
  Item {
    id: axis
    anchors.bottom: parent.bottom
    x: root.plotLeft
    width: root.plotWidth
    height: startNote.height
    Note { id: startNote; anchors.left: parent.left; text: root.startLabel }
    Note { anchors.right: parent.right; text: root.endLabel }
  }

  Note { anchors.centerIn: parent; visible: root.samples.length < 2; text: root.emptyLabel }

  Rectangle {
    visible: root.reading !== null
    x: root.reading ? Math.round(root.px(root.reading.time)) : 0
    width: 1
    height: parent.height - axis.height
    color: root.line
    opacity: 0.6
  }
  Rectangle {
    objectName: "historyBubble"
    visible: root.reading !== null
    z: 2
    width: bubbleText.implicitWidth + Style.space(16)
    height: bubbleText.implicitHeight + Style.space(8)
    x: root.reading ? Math.max(0, Math.min(root.width - width, root.px(root.reading.time) - width / 2)) : 0
    // Between the two graphs, where it hides neither line's peaks.
    y: tempStrip.height + Style.space(3) - height / 2
    radius: Style.space(4)
    color: Commons.Color.background
    border.color: root.line
    border.width: 1
    Text {
      id: bubbleText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.reading ? root.readingLabel(root.now - root.reading.time, root.reading.temp, root.reading.speed) : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: true
    }
  }
}
