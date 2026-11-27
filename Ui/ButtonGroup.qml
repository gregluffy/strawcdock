import QtQuick
import qs.Commons

// Segmented control. options: [{ value, label, tooltip? }]
Item {
  id: group
  property var options: []
  property string value: ""
  signal changed(string value)

  width: parent ? parent.width : implicitWidth
  implicitWidth: buttons.implicitWidth
  height: Style.spacing.popupRowHeight

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: Style.normalFill
    border.width: 1
    border.color: Style.normalBorderColor
  }

  Row {
    id: buttons
    anchors.fill: parent
    anchors.margins: 2
    spacing: 2
    Repeater {
      model: group.options
      delegate: Rectangle {
        id: seg
        required property var modelData
        required property int index
        readonly property bool selected: String(modelData.value) === group.value
        width: (buttons.width - buttons.spacing * (group.options.length - 1)) / Math.max(1, group.options.length)
        height: buttons.height
        radius: Math.max(0, Style.cornerRadius - 2)
        color: selected ? Color.accent : (segMouse.containsMouse ? Style.hoverFill : "transparent")
        Text {
          anchors.centerIn: parent
          width: parent.width - 8
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: String(seg.modelData.label)
          color: seg.selected ? Theme.accentOn : Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: seg.selected
        }
        MouseArea {
          id: segMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: if (!seg.selected) group.changed(String(seg.modelData.value))
        }
        PanelToolTip {
          visible: segMouse.containsMouse && !!seg.modelData.tooltip
          text: String(seg.modelData.tooltip || "")
        }
      }
    }
  }
}
