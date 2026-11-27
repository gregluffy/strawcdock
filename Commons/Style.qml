pragma Singleton
import QtQuick
import Quickshell

// Sizes, fonts and fills. space(n) is in "design pixels" (1:1 at scale 1).
Singleton {
  id: style

  // Icon glyphs (line style, menus) come from a Nerd Font; use one for all
  // text when it's installed, like Omarchy does, else the COSMIC UI font.
  readonly property var nerdCandidates: ["JetBrainsMono Nerd Font", "JetBrainsMono Nerd Font Propo",
    "Symbols Nerd Font", "FiraCode Nerd Font", "Hack Nerd Font"]
  readonly property string nerdFamily: {
    var families = Qt.fontFamilies()
    for (var i = 0; i < nerdCandidates.length; i++)
      if (families.indexOf(nerdCandidates[i]) !== -1) return nerdCandidates[i]
    return ""
  }

  function space(n) { return Math.round(n) }

  readonly property QtObject font: QtObject {
    readonly property string family: style.nerdFamily !== "" ? style.nerdFamily : Theme.fontFamily
    readonly property int caption: 11
    readonly property int bodySmall: 12
    readonly property int body: 13
    readonly property int subtitle: 15
    readonly property int icon: 16
  }

  readonly property QtObject spacing: QtObject {
    readonly property int popupPadding: 12
    readonly property int popupRowHeight: 30
  }

  readonly property int cornerRadius: Math.round(Theme.radiusS)

  readonly property color normalFill: Theme.component
  readonly property color hoverFill: Theme.componentHover
  readonly property color pressedFill: Theme.componentPressed
  readonly property color selectedFill: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.25)
  readonly property color normalBorderColor: Qt.rgba(Theme.backgroundOn.r, Theme.backgroundOn.g, Theme.backgroundOn.b, 0.12)
}
