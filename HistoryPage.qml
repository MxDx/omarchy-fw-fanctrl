import QtQuick
import qs.Commons

Stage {
  id: root
  implicitHeight: Style.space(460)

  Readings {
    id: readings
    host: root.host
    peak: true
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.margins: Style.space(14)
  }
  HistoryGraph {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: readings.bottom
    anchors.bottom: parent.bottom
    anchors.margins: Style.space(14)
    samples: visible ? root.host.samples : []
    line: root.host.accent
    foreground: root.host.foreground
    fontFamily: root.host.fontFamily
    fontSize: Style.font.caption
    lineWidth: Math.max(2, Style.space(2))
    tempTitle: root.host.tr("hottest")
    fanTitle: root.host.tr("fan")
    startLabel: root.host.tr("history.start").arg(root.host.whole(10))
    endLabel: root.host.tr("history.now")
    emptyLabel: root.host.tr("history.empty")
    tempLabel: root.host.tempLabel
    speedLabel: root.host.speedLabel
    readingLabel: root.host.historyLabel
  }
}
