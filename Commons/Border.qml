pragma Singleton
import QtQuick
import Quickshell

// Border specs for BorderSurface. (Omarchy lets themes override borders per
// surface; COSMIC has no such thing, so these are plain color + width.)
Singleton {
  function localOrSurfaceSpec(surface, key, color, fallbackColor, width) {
    return { color: color || fallbackColor, width: width }
  }
  function none() { return { color: "transparent", width: 0 } }
}
