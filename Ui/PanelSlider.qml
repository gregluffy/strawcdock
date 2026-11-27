import QtQuick
import qs.Commons

// Slider that reports while dragging (liveValue) and commits on release.
Item {
  id: slider
  property real minimum: 0
  property real maximum: 1
  property real step: 0.1
  property bool integer: false
  property real value: 0
  readonly property real liveValue: dragging ? dragValue : value
  property bool dragging: false
  property real dragValue: value
  signal released(real value)

  height: 22

  function valueAt(x) {
    var f = Util.clamp((x - knob.width / 2) / Math.max(1, width - knob.width), 0, 1)
    var v = minimum + f * (maximum - minimum)
    v = minimum + Math.round((v - minimum) / step) * step
    v = Util.clamp(v, minimum, maximum)
    return integer ? Math.round(v) : Math.round(v * 1000) / 1000
  }

  readonly property real fraction: (liveValue - minimum) / Math.max(0.0001, maximum - minimum)

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: 4
    radius: 2
    color: Style.normalFill
    Rectangle {
      width: knob.x + knob.width / 2
      height: parent.height
      radius: 2
      color: Color.accent
    }
  }

  Rectangle {
    id: knob
    width: 16
    height: 16
    radius: 8
    anchors.verticalCenter: parent.verticalCenter
    x: Util.clamp(slider.fraction, 0, 1) * (slider.width - width)
    color: Color.accent
    border.width: 2
    border.color: Color.popups.background
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    preventStealing: true
    onPressed: function(m) { slider.dragValue = slider.valueAt(m.x); slider.dragging = true }
    onPositionChanged: function(m) { if (pressed) slider.dragValue = slider.valueAt(m.x) }
    onReleased: function(m) {
      slider.dragValue = slider.valueAt(m.x)
      slider.dragging = false
      slider.released(slider.dragValue)
    }
    onCanceled: slider.dragging = false
  }
}
