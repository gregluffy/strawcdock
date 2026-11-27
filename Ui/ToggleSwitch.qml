import QtQuick
import qs.Commons

Item {
  id: sw
  property bool checked: false
  signal toggled()

  width: 40
  height: 22

  Rectangle {
    anchors.fill: parent
    radius: height / 2
    color: sw.checked ? Color.accent : Style.normalFill
    border.width: sw.checked ? 0 : 1
    border.color: Style.normalBorderColor
    Behavior on color { ColorAnimation { duration: 120 } }

    Rectangle {
      width: parent.height - 6
      height: width
      radius: width / 2
      y: 3
      x: sw.checked ? parent.width - width - 3 : 3
      color: sw.checked ? Theme.accentOn : Color.popups.text
      Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: sw.toggled()
  }
}
