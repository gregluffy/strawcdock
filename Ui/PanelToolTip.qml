import QtQuick
import qs.Commons

// Small hint shown above its parent.
Rectangle {
  id: tip
  property string text: ""
  z: 1000
  width: label.implicitWidth + 16
  height: label.implicitHeight + 8
  x: parent ? (parent.width - width) / 2 : 0
  y: -height - 6
  radius: Style.cornerRadius
  color: Color.tooltip.background
  border.width: 1
  border.color: Color.tooltip.border
  Text {
    id: label
    anchors.centerIn: parent
    text: tip.text
    color: Color.tooltip.text
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
}
