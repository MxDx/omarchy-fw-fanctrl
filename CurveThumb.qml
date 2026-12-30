import QtQuick
import qs.Commons

Rectangle {
  id: root
  required property var host
  property var points: []
  property bool highlighted: false

  width: Style.space(56)
  height: Style.space(34)
  radius: Math.min(Style.cornerRadius, Style.space(4))
  color: Qt.rgba(host.foreground.r, host.foreground.g, host.foreground.b, 0.05)
  CurveGraph {
    anchors.fill: parent
    curve: root.points
    line: root.highlighted ? root.host.accent : root.host.dim
    foreground: root.host.foreground
  }
}
