import QtQuick
import qs.Commons
import "Model.js" as Model

// The figures above a graph: what the sensors and fans are doing now, or the
// point being edited.
Row {
  id: root
  required property var host
  property bool editing: false
  property bool peak: false
  readonly property var point: editing ? host.editPoint : null

  spacing: Style.space(28)

  component Reading: Column {
    property alias label: caption.text
    property alias value: figure.text
    property alias tint: figure.color
    spacing: Style.space(2)
    FanLabel { id: caption; host: root.host; color: root.host.dim; font.pixelSize: Style.font.caption }
    FanLabel { id: figure; host: root.host; font.pixelSize: Style.font.title; font.bold: true }
  }

  Reading {
    label: root.host.tr(root.editing ? "edit.temp" : "hottest")
    value: (root.point ? root.host.whole(root.point.temp) : root.host.degrees) + " °C"
    tint: root.host.hot && !root.editing ? root.host.urgent : root.host.foreground
  }
  Reading {
    visible: !root.editing && !isNaN(root.host.cpuTemperature)
    label: root.host.tr("cpu")
    value: visible ? root.host.whole(root.host.cpuTemperature) + " °C" : ""
  }
  Reading {
    label: root.host.tr(root.editing ? "edit.speed" : "fan")
    value: root.point ? root.host.whole(root.point.speed) + "%"
      : root.host.controlled ? root.host.whole(root.host.info.speed) + "%" : root.host.tr("firmware")
  }
  Reading {
    visible: root.peak && root.host.samples.length > 0
    label: root.host.tr("history.peak")
    value: visible ? root.host.whole(Model.peak(root.host.samples)) + " °C" : ""
  }
}
