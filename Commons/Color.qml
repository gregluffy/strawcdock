pragma Singleton
import QtQuick
import Quickshell

// Semantic colors the dock uses, mapped from the COSMIC theme.
Singleton {
  readonly property color foreground: Theme.backgroundOn
  readonly property color accent: Theme.accent
  readonly property color urgent: Theme.destructive

  readonly property QtObject bar: QtObject {
    readonly property color background: Theme.background
  }
  readonly property QtObject popups: QtObject {
    readonly property color background: Theme.background
    readonly property color text: Theme.backgroundOn
    readonly property color border: Qt.rgba(Theme.backgroundOn.r, Theme.backgroundOn.g, Theme.backgroundOn.b, 0.16)
  }
  readonly property QtObject tooltip: QtObject {
    readonly property color background: Theme.primary
    readonly property color text: Theme.primaryOn
    readonly property color border: Qt.rgba(Theme.primaryOn.r, Theme.primaryOn.g, Theme.primaryOn.b, 0.16)
  }
}
