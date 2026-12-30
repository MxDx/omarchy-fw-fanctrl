import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.mxdx.fw-fanctrl"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property var panel: panelLoader.item
  readonly property var info: panel ? panel.info : null
  readonly property bool offline: panel !== null && panel.loaded && info === null
  readonly property bool opened: panel ? panel.opened === true : false
  readonly property bool popoutSwitchClosing: panel ? panel.popoutSwitchClosing === true : false

  function injectPanel() {
    if (!panel) return
    panel.bar = root.bar
    panel.settings = root.settings
    panel.anchorItem = button
    panel.hostWidget = root
  }
  function open() { if (panel) panel.open() }
  function close() { if (panel) panel.close() }
  function closeForPopoutSwitch() { if (panel) panel.closeForPopoutSwitch() }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    source: Qt.resolvedUrl("Panel.qml")
    onLoaded: root.injectPanel()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.panel !== null && root.panel.hot
    dimmed: root.offline
    text: root.info === null ? (root.offline ? "󰠝" : "󰈐")
      : (root.vertical ? "󰈐" : "󰈐 " + Commons.I18n.formatNumber(Math.round(root.info.temperature)) + "°")
    tooltipText: root.panel ? root.panel.barTooltip : ""
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.panel) root.panel.toggle()
    }
  }
}
