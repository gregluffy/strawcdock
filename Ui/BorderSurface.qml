import QtQuick

// A filled, rounded rectangle with an optional border spec { color, width }.
Rectangle {
  property var borderSpec: ({ color: "transparent", width: 0 })
  border.color: borderSpec && borderSpec.color ? borderSpec.color : "transparent"
  border.width: borderSpec && borderSpec.width ? borderSpec.width : 0
}
