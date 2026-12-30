import QtQuick
import qs.Commons

Text {
  required property var host
  textFormat: Text.PlainText
  horizontalAlignment: Text.AlignLeft
  color: host.foreground
  font.family: host.fontFamily
  font.pixelSize: Style.font.body
  elide: Text.ElideRight
}
