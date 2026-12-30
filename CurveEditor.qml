import QtQuick
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Under the graph while a curve is edited: how fast it reacts, and its name.
Column {
  id: root
  required property var host
  spacing: Style.space(12)

  // The panel's own keys rest while a name is typed.
  Connections {
    target: root.host
    function onEditingChanged() { nameField.text = root.host.editTarget }
  }

  Column {
    width: parent.width
    spacing: Style.space(4)
    Item {
      width: parent.width
      implicitHeight: reactionTitle.implicitHeight
      FanLabel { host: root.host; id: reactionTitle; anchors.left: parent.left; text: root.host.tr("reaction"); font.bold: true }
      FanLabel { host: root.host; anchors.right: parent.right; text: root.host.tr("reaction.value").arg(root.host.whole(root.host.editAverage)); color: root.host.dim }
    }
    // Calm on the left, so the value runs backwards.
    PanelSlider {
      width: parent.width
      bar: root.host.bar
      integer: true
      minimum: -Model.CALMEST
      maximum: -Model.FASTEST
      value: -Math.max(Model.FASTEST, Math.min(Model.CALMEST, root.host.editAverage))
      onMoved: function(value) { root.host.setAverage(-value) }
    }
    Item {
      width: parent.width
      implicitHeight: calm.implicitHeight
      FanLabel { host: root.host; id: calm; anchors.left: parent.left; text: root.host.tr("reaction.calm"); color: root.host.dim; font.pixelSize: Style.font.caption }
      FanLabel { host: root.host; anchors.right: parent.right; text: root.host.tr("reaction.fast"); color: root.host.dim; font.pixelSize: Style.font.caption }
    }
    FanLabel {
      host: root.host
      width: parent.width
      topPadding: Style.space(4)
      wrapMode: Text.WordWrap
      color: root.host.dim
      font.pixelSize: Style.font.bodySmall
      text: root.host.tr("reaction.hint").arg(root.host.whole(root.host.editAverage))
    }
  }

  Column {
    width: parent.width
    spacing: Style.space(6)
    FanLabel { host: root.host; width: parent.width; wrapMode: Text.WordWrap; color: root.host.dim; font.pixelSize: Style.font.bodySmall; text: root.host.tr("edit.hint") }
    Item {
      width: parent.width
      implicitHeight: nameField.implicitHeight + Style.space(6)
      FanLabel {
        host: root.host
        id: nameLabel
        anchors.left: parent.left
        anchors.verticalCenter: nameField.verticalCenter
        text: root.host.tr("name")
        font.bold: true
      }
      TextField {
        id: nameField
        onActiveFocusChanged: root.host.typing = activeFocus
        anchors.left: nameLabel.right
        anchors.leftMargin: Style.space(12)
        anchors.right: copyButton.left
        anchors.rightMargin: Style.space(8)
        anchors.bottom: parent.bottom
        maximumLength: 40
        foreground: root.host.foreground
        font.family: root.host.fontFamily
        font.pixelSize: Style.font.bodySmall
        onTextEdited: { root.host.deleteArmed = false; root.host.editTarget = Model.cleanName(text) }
        onAccepted: root.host.saveEdit()
        // Leaves the field first; the panel's own keys work again after that.
        Keys.onPressed: function(event) {
          if (event.key !== Qt.Key_Escape && event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab) return
          root.host.focusKeys()
          event.accepted = true
        }
      }
      Button {
        id: copyButton
        anchors.right: parent.right
        anchors.verticalCenter: nameField.verticalCenter
        bordered: true
        enabled: root.host.editProblem === ""
        text: root.host.copied ? root.host.tr("copied") : root.host.tr("copy")
        foreground: root.host.foreground
        fontFamily: root.host.fontFamily
        fontSize: Style.font.caption
        onClicked: root.host.copyCurve()
      }
    }
    FanLabel {
      host: root.host
      readonly property string note: root.host.editProblem !== "" ? root.host.tr(root.host.editProblem)
        : root.host.editName === "" ? root.host.tr("edit.pasted")
        : Model.isStock(root.host.editName) ? root.host.tr("edit.savesAs").arg(root.host.editTarget)
        : root.host.editTarget !== root.host.editName ? root.host.tr("edit.renames").arg(root.host.editName).arg(root.host.editTarget) : ""
      visible: note !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      color: root.host.editProblem !== "" ? root.host.urgent : root.host.dim
      font.pixelSize: Style.font.bodySmall
      text: note
    }
  }
}
