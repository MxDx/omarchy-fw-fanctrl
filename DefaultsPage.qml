import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// What Automatic runs: one curve, or one for each power source.
Column {
  id: root
  required property var host
  readonly property int lastRow: host.curves.length + 1

  spacing: Style.space(14)

  component Switch: Toggle {
    property int row: 0
    width: root.width
    hasCursor: root.visible && root.host.cursorIndex === row
    foreground: root.host.foreground
    fontFamily: root.host.fontFamily
    onHovered: function(isHovered) { root.host.cursorIndex = isHovered ? row : -1 }
  }

  Switch {
    label: root.host.tr("power")
    description: root.host.tr(root.host.separate ? "power.on" : "power.off")
    checked: root.host.separate
    onClicked: root.host.toggleSeparate()
  }

  // Said here, or changing a default would seem to do nothing.
  Item {
    visible: root.host.info !== null && !(root.host.controlled && root.host.info.isDefault)
    width: parent.width
    implicitHeight: Math.max(note.implicitHeight, automatic.implicitHeight)
    FanLabel {
      id: note
      host: root.host
      anchors.left: parent.left
      anchors.right: automatic.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      wrapMode: Text.WordWrap
      color: root.host.dim
      font.pixelSize: Style.font.bodySmall
      text: !root.host.info ? "" : root.host.controlled ? root.host.tr("defaults.picked").arg(root.host.info.strategy) : root.host.tr("defaults.builtin")
    }
    FanButton {
      id: automatic
      host: root.host
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: root.host.tr("defaults.use")
      onClicked: root.host.chooseMode({ kind: "auto", name: "" })
    }
  }

  component Source: Column {
    id: source
    property bool battery: false
    readonly property string chosen: !root.host.info ? "" : battery && root.host.separate ? root.host.info.batteryStrategy : root.host.info.defaultStrategy
    readonly property var curve: Model.find(root.host.curves, chosen)
    readonly property bool inUse: root.host.controlled && !root.host.boosting && root.host.info.isDefault && root.host.onBattery === battery

    width: (root.width - Style.space(20)) / 2
    spacing: Style.space(2)
    enabled: !battery || root.host.separate
    opacity: enabled ? 1 : 0.4

    Item {
      width: parent.width
      implicitHeight: heading.implicitHeight + Style.space(6)
      PanelSectionHeader {
        id: heading
        anchors.left: parent.left
        text: root.host.tr(source.battery ? "power.battery" : root.host.separate ? "power.plugged" : "power.always")
        font.capitalization: Font.AllUppercase
        foreground: root.host.foreground
        fontFamily: root.host.fontFamily
      }
      FanLabel {
        host: root.host
        visible: source.inUse && source.enabled
        anchors.right: parent.right
        text: root.host.tr("defaults.inUse")
        color: root.host.accent
        font.pixelSize: Style.font.caption
      }
    }
    Stage {
      host: root.host
      width: parent.width
      implicitHeight: Style.space(150)
      CurveGraph {
        anchors.fill: parent
        anchors.margins: Style.space(8)
        inset: Style.space(8)
        filled: true
        axis: true
        fontFamily: root.host.fontFamily
        fontSize: Style.font.caption
        tempLabel: root.host.tempLabel
        speedLabel: root.host.speedLabel
        readingLabel: root.host.readingLabel
        lineWidth: Math.max(2, Style.space(2))
        line: root.host.accent
        foreground: root.host.foreground
        curve: source.curve ? source.curve.points : []
        preview: {
          var at = root.host.cursorIndex - 1
          var other = root.visible && source.enabled && root.host.batteryColumn === source.battery ? root.host.curves[at] : null
          return other && other.name !== source.chosen ? other.points : []
        }
      }
    }
    Item { width: 1; height: Style.space(4) }
    Repeater {
      model: root.host.curves.length
      CursorSurface {
        id: row
        required property int index
        readonly property var entry: root.host.curves[index] || ({ name: "", points: [], average: 0 })
        readonly property bool isChosen: entry.name === source.chosen
        width: source.width
        implicitHeight: Style.space(30)
        height: implicitHeight
        foreground: root.host.foreground
        current: isChosen
        hasCursor: root.visible && root.host.batteryColumn === source.battery && root.host.cursorIndex === index + 1
        HoverHandler {
          onHoveredChanged: {
            if (hovered) { root.host.batteryColumn = source.battery; root.host.cursorIndex = row.index + 1 }
            else if (row.hasCursor) root.host.cursorIndex = -1
          }
        }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.host.setDefault(source.battery, row.entry.name)
        }
        FanLabel {
          id: name
          host: root.host
          anchors.left: parent.left
          anchors.leftMargin: Style.space(10)
          anchors.right: facts.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: row.entry.name
          color: row.isChosen ? root.host.accent : root.host.foreground
          font.bold: row.isChosen
        }
        FanLabel {
          id: facts
          host: root.host
          anchors.right: parent.right
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          text: root.host.summary(row.entry)
          color: root.host.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
  }

  Row {
    spacing: Style.space(20)
    Source {}
    Source { battery: true }
  }

  PanelSeparator { foreground: root.host.foreground }

  Switch {
    row: root.lastRow
    label: root.host.tr("alerts")
    description: root.host.tr("alerts.hint")
    checked: root.host.alerts
    onClicked: root.host.toggleAlerts()
  }
}
