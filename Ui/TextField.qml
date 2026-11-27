import QtQuick
import qs.Commons

// Single-line text input with a placeholder.
Rectangle {
  id: field
  property alias text: input.text
  property string placeholderText: ""
  property color foreground: Color.popups.text
  property int verticalPadding: 4
  signal editingFinished()

  height: input.implicitHeight + verticalPadding * 2
  radius: Style.cornerRadius
  color: Style.normalFill
  border.width: 1
  border.color: input.activeFocus ? Color.accent : Style.normalBorderColor

  TextInput {
    id: input
    anchors.fill: parent
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    verticalAlignment: TextInput.AlignVCenter
    color: field.foreground
    selectionColor: Color.accent
    selectedTextColor: Theme.accentOn
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    clip: true
    onEditingFinished: field.editingFinished()
    Keys.forwardTo: [field]

    Text {
      anchors.fill: parent
      verticalAlignment: Text.AlignVCenter
      visible: input.text.length === 0 && !input.activeFocus
      text: field.placeholderText
      color: Util.alpha(field.foreground, 0.4)
      font: input.font
      elide: Text.ElideRight
    }
  }
}
