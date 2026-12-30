import QtQuick
import qs.Commons
import qs.Ui

Button {
  required property var host
  bordered: true
  enabled: !host.busy
  foreground: host.foreground
  fontFamily: host.fontFamily
  fontSize: Style.font.caption
}
