pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The current COSMIC theme, read from ~/.config/cosmic (live: COSMIC rewrites
// these files when the theme, accent or dark/light mode changes).
Singleton {
  id: theme

  readonly property string home: Quickshell.env("HOME")
  readonly property string cosmicDir: home + "/.config/cosmic"
  property bool dark: true
  readonly property string themeDir: cosmicDir + "/com.system76.CosmicTheme." + (dark ? "Dark" : "Light") + "/v2/"

  // Fallbacks: COSMIC's default dark theme.
  property color background: "#1b1b1b"
  property color backgroundOn: "#e4e4e4"
  property color primary: "#2b2b2b"
  property color primaryOn: "#ffffff"
  property color component: "#3b3b3b"
  property color componentHover: "#4f4f4f"
  property color componentPressed: "#636363"
  property color componentBorder: "#bebebe"
  property color divider: "#5c5c5c"
  property color accent: "#63d0df"
  property color accentOn: "#000000"
  property color destructive: "#ffa09a"
  property color warning: "#ffa37d"
  property real radiusS: 8
  property real radiusM: 16
  property string fontFamily: "Open Sans"

  // "#RRGGBBAA" (COSMIC) -> "#AARRGGBB" (Qt).
  function rgba(hex, fallback) {
    var m = /^#?([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$/.exec(String(hex || ""))
    if (!m) return fallback
    return "#" + (m[2] || "ff") + m[1]
  }

  // Value of `key: "#..."` at the top level of a RON struct (no nesting).
  function topColor(text, key, fallback) {
    var depth = 0
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (depth === 1) {
        var m = new RegExp("^\\s*" + key + ":\\s*\"(#[0-9A-Fa-f]+)\"").exec(line)
        if (m) return rgba(m[1], fallback)
      }
      depth += (line.match(/\(/g) || []).length - (line.match(/\)/g) || []).length
    }
    return fallback
  }

  // Value of `key: "#..."` inside the `component: ( ... )` block.
  function componentColor(text, key, fallback) {
    var m = /component:\s*\(([\s\S]*?)\)/.exec(String(text || ""))
    if (!m) return fallback
    var k = new RegExp("\\b" + key + ":\\s*\"(#[0-9A-Fa-f]+)\"").exec(m[1])
    return k ? rgba(k[1], fallback) : fallback
  }

  FileView {
    path: theme.cosmicDir + "/com.system76.CosmicTheme.Mode/v1/is_dark"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: theme.dark = String(text()).trim() !== "false"
  }

  FileView {
    path: theme.themeDir + "background"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var t = text()
      theme.background = theme.topColor(t, "base", theme.background)
      theme.backgroundOn = theme.topColor(t, "on", theme.backgroundOn)
      theme.divider = theme.topColor(t, "divider", theme.divider)
    }
  }

  FileView {
    path: theme.themeDir + "primary"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var t = text()
      theme.primary = theme.topColor(t, "base", theme.primary)
      theme.primaryOn = theme.topColor(t, "on", theme.primaryOn)
      theme.component = theme.componentColor(t, "base", theme.component)
      theme.componentHover = theme.componentColor(t, "hover", theme.componentHover)
      theme.componentPressed = theme.componentColor(t, "pressed", theme.componentPressed)
      theme.componentBorder = theme.componentColor(t, "border", theme.componentBorder)
    }
  }

  FileView {
    path: theme.themeDir + "accent"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      theme.accent = theme.topColor(text(), "base", theme.accent)
      theme.accentOn = theme.topColor(text(), "on", theme.accentOn)
    }
  }

  FileView {
    path: theme.themeDir + "destructive"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: theme.destructive = theme.topColor(text(), "base", theme.destructive)
  }

  FileView {
    path: theme.themeDir + "corner_radii"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var t = String(text())
      var s = /radius_s:\s*\(\s*([0-9.]+)/.exec(t)
      var m = /radius_m:\s*\(\s*([0-9.]+)/.exec(t)
      if (s) theme.radiusS = Number(s[1])
      if (m) theme.radiusM = Number(m[1])
    }
  }

  FileView {
    path: theme.themeDir + "font"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var f = /family:\s*"([^"]+)"/.exec(String(text()))
      if (f) theme.fontFamily = f[1]
    }
  }
}
