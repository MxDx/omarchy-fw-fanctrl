import QtQuick
import qs.Ui
import "Model.js" as Model

Toggle {
  required property var host
  enabled: host.controlled && !host.editing
  opacity: enabled ? 1 : 0.5
  label: host.tr("boost")
  description: host.boostEnd !== "" ? host.tr("boost.on").arg(host.boostEnd).arg(host.info.isDefault ? host.tr("mode.auto") : host.info.strategy)
    : host.tr("boost.off").arg(host.whole(Model.BOOST_TIME / 60000))
  checked: host.boosting
  hasCursor: visible && host.cursorIndex === host.modes.length
  foreground: host.foreground
  fontFamily: host.fontFamily
  onHovered: function(isHovered) { host.cursorIndex = isHovered ? host.modes.length : -1 }
  onClicked: host.toggleBoost()
}
