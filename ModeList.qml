import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Everything the fans can follow right now, one of which always is: the
// defaults, a curve picked by hand, or the laptop's own control.
Column {
  id: root
  required property var host
  // Adds a button to edit each curve.
  property bool editable: false

  spacing: Style.space(2)

  Item {
    width: parent.width
    implicitHeight: header.implicitHeight + Style.space(4)
    PanelSectionHeader {
      id: header
      anchors.left: parent.left
      text: root.host.tr("modes")
      font.capitalization: Font.AllUppercase
      foreground: root.host.foreground
      fontFamily: root.host.fontFamily
    }
    FanLabel {
      host: root.host
      anchors.right: parent.right
      anchors.rightMargin: Style.space(12)
      text: root.host.tr("curves.at").arg(root.host.degrees)
      color: root.host.dim
      font.pixelSize: Style.font.caption
    }
  }

  // Rows are kept by count, so a refresh does not rebuild them under the pointer.
  Repeater {
    model: root.host.modes.length

    CursorSurface {
      id: row
      required property int index
      readonly property var mode: root.host.modes[index] || ({ kind: "", name: "" })
      readonly property bool isCurrent: Model.isCurrent(mode, root.host.info)
      // Automatic stands for whichever default is running.
      readonly property var shown: mode.kind === "auto" ? root.host.automaticCurve : Model.find(root.host.curves, mode.name)

      width: root.width
      implicitHeight: Style.space(46)
      height: implicitHeight
      foreground: root.host.foreground
      current: isCurrent
      hasCursor: root.visible && root.host.cursorIndex === index

      HoverHandler {
        onHoveredChanged: {
          if (hovered) root.host.cursorIndex = row.index
          else if (root.host.cursorIndex === row.index) root.host.cursorIndex = -1
        }
      }
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.host.chooseMode(row.mode)
      }

      CurveThumb {
        id: thumb
        host: root.host
        anchors.left: parent.left
        anchors.leftMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        points: row.shown ? row.shown.points : []
        highlighted: row.isCurrent
        FanLabel {
          host: root.host
          visible: row.mode.kind === "builtin"
          anchors.centerIn: parent
          text: "󰌢"
          color: row.isCurrent ? root.host.accent : root.host.dim
          font.pixelSize: Style.font.title
        }
      }

      Column {
        anchors.left: thumb.right
        anchors.leftMargin: Style.space(12)
        anchors.right: edit.visible ? edit.left : percent.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)
        FanLabel {
          host: root.host
          width: parent.width
          text: row.mode.kind === "curve" ? row.mode.name : root.host.tr("mode." + row.mode.kind)
          font.bold: true
        }
        FanLabel {
          host: root.host
          width: parent.width
          text: row.mode.kind === "auto" ? root.host.defaultsSummary
            : row.mode.kind === "builtin" ? root.host.tr("mode.builtin.hint") : root.host.summary(row.shown)
          color: root.host.dim
          font.pixelSize: Style.font.caption
        }
      }

      Button {
        id: edit
        visible: root.editable && row.mode.kind === "curve"
        anchors.right: percent.left
        anchors.verticalCenter: parent.verticalCenter
        iconText: "󰏫"
        tooltipText: root.host.tr("edit")
        foreground: root.host.dim
        fontFamily: root.host.fontFamily
        fontSize: Style.font.caption
        onClicked: root.host.startEdit(row.mode.name)
      }
      FanLabel {
        id: percent
        host: root.host
        anchors.right: parent.right
        anchors.rightMargin: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        // One width for all, so the edit buttons line up.
        width: Style.space(38)
        horizontalAlignment: Text.AlignRight
        text: root.host.info && row.shown ? root.host.speedLabel(Model.speedAt(row.shown.points, root.host.info.temperature)) : ""
        color: row.isCurrent ? root.host.accent : root.host.dim
        font.bold: row.isCurrent
      }
    }
  }
}
