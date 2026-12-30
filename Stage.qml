import QtQuick
import qs.Commons
import qs.Ui

// The tinted well graphs sit in, with the same quiet dot lattice hyprmoncfg
// draws behind its displays.
BorderSurface {
  id: root
  required property var host

  height: implicitHeight
  color: Qt.rgba(host.foreground.r, host.foreground.g, host.foreground.b, 0.035)
  borderSpec: Border.none()
  radius: Style.cornerRadius

  Canvas {
    anchors.fill: parent
    anchors.margins: Style.space(6)
    property color dotColor: Qt.rgba(root.host.foreground.r, root.host.foreground.g, root.host.foreground.b, 0.13)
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
}
