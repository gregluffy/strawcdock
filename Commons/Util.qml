pragma Singleton
import QtQuick
import Quickshell

Singleton {
  function alpha(c, a) {
    var col = Qt.color(c)
    return Qt.rgba(col.r, col.g, col.b, a)
  }

  function clamp(v, lo, hi) { return hi < lo ? lo : Math.max(lo, Math.min(hi, v)) }

  function fileUrl(path) {
    var p = String(path || "")
    if (p === "") return ""
    if (p.indexOf("file://") === 0) return p
    return "file://" + p.split("/").map(encodeURIComponent).join("/")
  }

  function shellQuote(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }

  function execDetached(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }

  // Mouse wheels send 120 per notch, touchpads send many small deltas;
  // turn either into whole steps and keep the remainder.
  function wheelSteps(accumulator, delta) {
    var total = accumulator + delta
    var steps = total > 0 ? Math.floor(total / 120) : Math.ceil(total / 120)
    return { steps: steps, remainder: total - steps * 120 }
  }
}
