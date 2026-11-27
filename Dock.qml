import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import qs.Commons
import "DockModel.js" as Model

// Dock host: owns settings, the COSMIC window list (through the strawc-cosmic
// helper), app grouping and the actions (launch / focus / close / pin).
// One DockWindow per screen renders it.
Item {
  id: root

  readonly property string home: Quickshell.env("HOME")
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || root.home + "/.config") + "/strawcdock"
  readonly property string configPath: root.configDir + "/config.json"

  // Settings object from config.json.
  property var entry: ({})
  readonly property var settings: Model.normalizeSettings(entry)
  onSettingsChanged: annotateClients()

  // Windows from the helper, annotated with appKey/entryId.
  property var clients: []
  property string activeAddress: ""
  property var urgentAddresses: ({})
  // entryId -> { t: launch time, count: windows it had }, cleared once it
  // gains a window (or after a timeout).
  property var launching: ({})
  // Unpinned app keys in first-seen order, so running apps don't reshuffle.
  property var runningOrder: []
  property var iconIndex: ({})
  property var pendingIconIndex: ({})
  property var _classCache: ({})

  // User icon overrides for the mono/line styles:
  // <config>/strawcdock/dock-icons/<desktop-id or window class>.svg|png
  readonly property string customIconDir: root.configDir + "/dock-icons"
  property var customIcons: ({})

  FolderListModel {
    id: customIconFolder
    folder: Util.fileUrl(root.customIconDir)
    nameFilters: ["*.svg", "*.png"]
    showDirs: false
    onCountChanged: root.scanCustomIcons()
    onStatusChanged: if (status === FolderListModel.Ready) root.scanCustomIcons()
  }

  function scanCustomIcons() {
    var next = {}
    for (var i = 0; i < customIconFolder.count; i++) {
      var file = String(customIconFolder.get(i, "fileName"))
      var base = file.slice(0, file.lastIndexOf(".")).toLowerCase()
      if (base && next[base] === undefined) next[base] = Util.fileUrl(root.customIconDir + "/" + file)
    }
    root.customIcons = next
  }

  function customIconFor(entryId, cls) {
    var keys = [entryId, cls]
    for (var i = 0; i < keys.length; i++) {
      var k = String(keys[i] || "").toLowerCase()
      if (k && root.customIcons[k]) return root.customIcons[k]
    }
    return ""
  }

  // Re-point the folder model so it picks up a dock-icons dir created after
  // startup (it doesn't watch a folder that didn't exist yet).
  function rescanCustomIcons() {
    customIconFolder.folder = ""
    customIconFolder.folder = Util.fileUrl(root.customIconDir)
  }

  Process {
    id: customIconProc
    onExited: root.rescanCustomIcons()
  }

  // Pick an SVG/PNG and copy it to dock-icons/<desktop id or class>.<ext>.
  function chooseCustomIcon(app) {
    if (!app || customIconProc.running) return
    var key = String(app.entryId || (app.windows.length > 0 ? app.windows[0].cls : "") || app.key).toLowerCase()
    if (!key) return
    customIconProc.command = ["bash", "-c", [
      'f=$(zenity --file-selection --title="Dock icon for $3" --file-filter="Images (svg, png) | *.svg *.png *.SVG *.PNG") || exit 0;',
      'ext=${f##*.}; ext=${ext,,};',
      'case $ext in svg|png) ;; *) exit 1;; esac;',
      'mkdir -p "$1" && rm -f "$1/$2.svg" "$1/$2.png" && cp -- "$f" "$1/$2.$ext"'
    ].join(" "), "_", root.customIconDir, key, String(app.name || key)]
    customIconProc.running = true
  }

  function resetCustomIcon(app) {
    if (!app || !app.customIcon || customIconProc.running) return
    var path = decodeURIComponent(String(app.customIcon).replace(/^file:\/\//, ""))
    customIconProc.command = ["rm", "-f", "--", path]
    customIconProc.running = true
  }
  property var _rawClients: []

  // Bumped to ask every dock to reveal itself for a moment (IPC `reveal`).
  property int peekSerial: 0

  // Asks the dock on the focused monitor to open a popup (IPC).
  signal popupRequested(string mode, string appKey)

  // ------------------------------------------------------------ settings

  function loadConfig(text) {
    var parsed = null
    try {
      parsed = JSON.parse(text || "{}")
    } catch (e) {
      console.warn("strawcdock: could not parse config.json:", e)
      return
    }
    var next = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({})
    if (JSON.stringify(next) !== JSON.stringify(root.entry)) root.entry = next
  }

  function updateSettings(patch) {
    var next = Model.cloneJson(root.entry) || {}
    for (var k in patch) next[k] = patch[k]
    root.entry = next
    configFile.writePending = true
    configFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  function setPinned(ids) {
    root.updateSettings({ pinned: ids.slice() })
  }

  function isPinned(entryId) {
    return root.settings.pinned.indexOf(String(entryId)) !== -1
  }

  function pin(entryId) {
    var id = Model.normalizeDesktopId(entryId)
    if (!id || root.isPinned(id)) return
    var next = root.settings.pinned.slice()
    next.push(id)
    root.setPinned(next)
  }

  function unpin(entryId) {
    var id = Model.normalizeDesktopId(entryId)
    root.setPinned(root.settings.pinned.filter(function(p) { return p !== id }))
  }

  // Hot-reloads when edited by hand. Our own writes also trigger a change
  // notification; reloading then is harmless (same content).
  FileView {
    id: configFile
    property bool writePending: false
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfig(text())
    onFileChanged: reload()
    onLoadFailed: root.loadConfig("{}")
    onSaved: writePending = false
    onSaveFailed: function(error) {
      writePending = false
      // The directory may not exist yet on first save.
      Quickshell.execDetached(["mkdir", "-p", root.configDir])
      retrySave.restart()
    }
  }

  Timer {
    id: retrySave
    interval: 300
    onTriggered: configFile.setText(JSON.stringify(root.entry, null, 2) + "\n")
  }

  // ------------------------------------------------------ desktop entries

  function desktopEntries() {
    return DesktopEntries.applications.values || []
  }

  function entryById(id) {
    try { return DesktopEntries.byId(String(id)) } catch (e) { return null }
  }

  function entryForClass(cls) {
    var key = String(cls || "").toLowerCase()
    if (!key) return null
    if (root._classCache[key] !== undefined) return root._classCache[key]
    var found = Model.bestEntryForClass(cls, root.desktopEntries())
    if (!found) {
      try { found = DesktopEntries.heuristicLookup(cls) } catch (e) { found = null }
    }
    root._classCache[key] = found || null
    return found || null
  }

  function iconSource(icon, fallbackName) {
    var value = String(icon || "")
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    var names = [value, String(fallbackName || ""), String(fallbackName || "").toLowerCase()]
    for (var i = 0; i < names.length; i++) {
      var name = names[i]
      if (!name) continue
      var indexed = root.iconIndex[name]
      if (indexed) return Util.fileUrl(indexed)
      var themed = Quickshell.iconPath(name, true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() {
      root._classCache = ({})
      iconIndexDebounce.restart()
      root.annotateClients()
    }
  }

  // Themed lookups miss icons installed after the shell started (Qt caches the
  // theme), so index app icons on disk as a fallback — same as the app menu.
  Process {
    id: iconIndexScan
    command: ["bash", "-c", [
      'dirs="$HOME/.icons $HOME/.local/share/icons $HOME/.local/share/applications/icons";',
      'IFS=":"; for d in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do dirs="$dirs $d/icons"; done; unset IFS;',
      'for ext in svg png; do',
      '  for base in $dirs; do [[ -d $base ]] && find "$base" \\( -path "*/apps/*" -o -path "*/applications/icons/*" \\) -name "*.$ext" 2>/dev/null; done;',
      '  find /usr/share/pixmaps -maxdepth 1 -name "*.$ext" 2>/dev/null;',
      'done'
    ].join(" ")]
    stdout: SplitParser {
      onRead: function(line) {
        var path = String(line || "").trim()
        if (!path) return
        var file = path.slice(path.lastIndexOf("/") + 1)
        var name = file.slice(0, file.lastIndexOf("."))
        if (name && root.pendingIconIndex[name] === undefined) root.pendingIconIndex[name] = path
      }
    }
    onStarted: root.pendingIconIndex = ({})
    onExited: root.iconIndex = root.pendingIconIndex
  }

  Timer {
    id: iconIndexDebounce
    interval: 750
    onTriggered: if (!iconIndexScan.running) iconIndexScan.running = true
  }

  // --------------------------------------------------------------- windows

  // Path of the compositor bridge (see helper/). Installed next to the QML.
  readonly property string helperPath: {
    var override = Quickshell.env("STRAWCDOCK_HELPER")
    if (override) return override
    return decodeURIComponent(String(Qt.resolvedUrl("bin/strawc-cosmic")).replace(/^file:\/\//, ""))
  }

  // Outputs and workspaces as reported by the compositor.
  property var outputs: []
  property var workspaces: []

  Process {
    id: helper
    command: [root.helperPath]
    running: true
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) {
        var state
        try { state = JSON.parse(line) } catch (e) { return }
        root.outputs = state.outputs || []
        root.workspaces = state.workspaces || []
        root._rawClients = state.windows || []
        var active = ""
        for (var i = 0; i < root._rawClients.length; i++)
          if (root._rawClients[i].activated) active = Model.normalizeAddress(root._rawClients[i].address)
        root.activeAddress = active
        root.annotateClients()
      }
    }
    stderr: SplitParser {
      onRead: function(line) { console.warn("strawc-cosmic:", line) }
    }
    onExited: function(code) {
      console.warn("strawcdock: helper exited with code", code, "- restarting")
      helperRestart.restart()
    }
  }

  Timer {
    id: helperRestart
    interval: 1500
    onTriggered: helper.running = true
  }

  function send(line) {
    if (helper.running) helper.write(line + "\n")
  }

  // The output holding the focused window (best guess for "focused monitor").
  readonly property string focusedMonitor: {
    for (var i = 0; i < root.clients.length; i++)
      if (root.clients[i].address === root.activeAddress) return root.clients[i].monitor
    var screens = Quickshell.screens
    return screens.length > 0 ? String(screens[0].name) : ""
  }

  function outputInfo(name) {
    for (var i = 0; i < root.outputs.length; i++) if (root.outputs[i].name === name) return root.outputs[i]
    return null
  }

  function activeWorkspaceFor(name) {
    var o = root.outputInfo(name)
    return o ? o.activeWorkspace : -1
  }

  // Assign every client to an app. Pinned entries win so a window lands on
  // its pinned icon even when several desktop entries claim the same class.
  function annotateClients() {
    var pinnedEntries = []
    var pinned = root.settings.pinned
    for (var p = 0; p < pinned.length; p++) {
      var pe = root.entryById(pinned[p])
      if (pe) pinnedEntries.push(pe)
    }

    var out = []
    var seen = {}
    var active = ""
    var counts = {}
    for (var i = 0; i < root._rawClients.length; i++) {
      var c = root._rawClients[i]
      if (!c || !c.class && !c.initialClass) continue
      var cls = String(c.class || c.initialClass)
      var entry = Model.bestEntryForClass(cls, pinnedEntries)
        || (c.initialClass ? Model.bestEntryForClass(String(c.initialClass), pinnedEntries) : null)
        || root.entryForClass(cls)
        || (c.initialClass ? root.entryForClass(String(c.initialClass)) : null)
      var address = Model.normalizeAddress(c.address)
      var item = {
        address: address,
        cls: cls,
        title: String(c.title || c.initialTitle || cls),
        workspaceId: c.workspace ? c.workspace.id : 0,
        workspaceName: c.workspace ? String(c.workspace.name || c.workspace.id) : "",
        monitor: String(c.monitor || ""),
        at: c.at || [0, 0],
        size: c.size || [0, 0],
        fullscreen: c.fullscreen === true,
        minimized: c.minimized === true,
        focusHistoryID: c.focusHistoryID,
        entryId: entry ? String(entry.id) : "",
        appKey: entry ? String(entry.id) : "class:" + cls.toLowerCase()
      }
      if (item.entryId) counts[item.entryId] = (counts[item.entryId] || 0) + 1
      seen[item.appKey] = true
      out.push(item)
    }

    var launchingChanged = false
    var nextLaunching = {}
    for (var id in root.launching) {
      if ((counts[id] || 0) > root.launching[id].count) launchingChanged = true
      else nextLaunching[id] = root.launching[id]
    }
    if (launchingChanged) root.launching = nextLaunching

    var order = root.runningOrder.filter(function(k) { return seen[k] === true })
    for (var j = 0; j < out.length; j++)
      if (order.indexOf(out[j].appKey) === -1) order.push(out[j].appKey)

    if (JSON.stringify(order) !== JSON.stringify(root.runningOrder)) root.runningOrder = order
    root.clients = out
  }

  Timer {
    // Launches that never produce a window stop bouncing eventually.
    interval: 2000
    running: Object.keys(root.launching).length > 0
    repeat: true
    onTriggered: {
      var now = Date.now()
      var next = {}
      var changed = false
      for (var id in root.launching) {
        if (now - root.launching[id].t < 12000) next[id] = root.launching[id]
        else changed = true
      }
      if (changed) root.launching = next
    }
  }

  // ------------------------------------------------------------ app model

  // Apps for one dock. Returns pinned apps (in pinned order) followed by
  // running unpinned apps. `screenName`/`workspaceId` scope the windows.
  function appsFor(screenName, workspaceId) {
    var s = root.settings
    var groups = {}
    for (var i = 0; i < root.clients.length; i++) {
      var c = root.clients[i]
      if (s.windowScope === "monitor" && c.monitor !== screenName) continue
      if (s.windowScope === "workspace" && c.workspaceId !== workspaceId) continue
      if (!groups[c.appKey]) groups[c.appKey] = []
      groups[c.appKey].push(c)
    }

    var apps = []
    for (var p = 0; p < s.pinned.length; p++) {
      var id = s.pinned[p]
      var entry = root.entryById(id)
      if (!entry && !groups[id]) continue
      apps.push(root.makeApp(id, entry, groups[id] || [], true, ""))
    }

    if (s.showRunning) {
      for (var r = 0; r < root.runningOrder.length; r++) {
        var key = root.runningOrder[r]
        if (!groups[key] || s.pinned.indexOf(key) !== -1) continue
        var windows = groups[key]
        var e = windows[0].entryId ? root.entryById(windows[0].entryId) : null
        apps.push(root.makeApp(key, e, windows, false, windows[0].cls))
      }
    }
    return apps
  }

  function makeApp(key, entry, windows, pinned, cls) {
    var sorted = Model.sortWindows(windows)
    var focused = false
    var urgent = false
    for (var i = 0; i < sorted.length; i++) {
      if (sorted[i].address === root.activeAddress) focused = true
      if (root.urgentAddresses[sorted[i].address]) urgent = true
    }
    var entryId = entry ? String(entry.id) : ""
    var windowClass = cls || (sorted.length > 0 ? sorted[0].cls : "")
    var name = entry ? String(entry.name || entryId) : Model.prettyClass(cls)
    return {
      key: key,
      entryId: entryId,
      name: name,
      glyph: Model.glyphFor(entryId, windowClass, name),
      customIcon: root.customIconFor(entryId, windowClass),
      icon: root.iconSource(entry ? entry.icon : "", cls || key),
      pinned: pinned,
      windows: sorted,
      focused: focused,
      urgent: urgent,
      launching: entryId !== "" && root.launching[entryId] !== undefined,
      canLaunch: entryId !== ""
    }
  }

  // --------------------------------------------------------------- actions

  function focusWindow(address) {
    var addr = Model.normalizeAddress(address)
    if (addr) root.send("activate " + addr)
  }

  function closeWindow(address) {
    var addr = Model.normalizeAddress(address)
    if (addr) root.send("close " + addr)
  }

  function minimizeWindow(address) {
    var addr = Model.normalizeAddress(address)
    if (addr) root.send("minimize " + addr)
  }

  function launch(entryId) {
    var id = Model.normalizeDesktopId(entryId)
    if (!id) return
    var count = 0
    for (var i = 0; i < root.clients.length; i++) if (root.clients[i].entryId === id) count++
    var next = {}
    for (var k in root.launching) next[k] = root.launching[k]
    next[id] = { t: Date.now(), count: count }
    root.launching = next
    var entry = root.entryById(id)
    if (entry && typeof entry.execute === "function") entry.execute()
    else Quickshell.execDetached(["gtk-launch", id + ".desktop"])
  }

  function runAction(action) {
    if (action && typeof action.execute === "function") action.execute()
  }

  // Jump the given monitor to its first empty workspace.
  function newWorkspace(monitorName) {
    root.send("newworkspace " + String(monitorName || ""))
  }

  // Session button: COSMIC's own log out / restart / shut down dialogs (with
  // the countdown and the chance to cancel).
  function session(action) {
    var map = { logout: "log-out", reboot: "restart", shutdown: "shutdown" }
    if (!map[action]) return
    Quickshell.execDetached(["cosmic-osd", map[action]])
  }

  function openAppGrid() {
    Quickshell.execDetached(["cosmic-app-library"])
  }

  // Scroll over an icon: step through that app's windows in a stable order.
  function cycle(app, direction) {
    if (!app || app.windows.length === 0) return
    var ordered = app.windows.slice().sort(function(a, b) { return a.address < b.address ? -1 : 1 })
    var idx = -1
    for (var i = 0; i < ordered.length; i++) if (ordered[i].address === root.activeAddress) idx = i
    var next = idx === -1 ? 0 : (idx + direction + ordered.length) % ordered.length
    root.focusWindow(ordered[next].address)
  }

  // Live previews need a Quickshell toplevel object; on COSMIC Quickshell has
  // none yet (it only knows the wlr protocol), so the picker shows icons.
  function toplevelFor(address) {
    return null
  }

  // ------------------------------------------------------------- screens

  // The "main" monitor: the configured one if it's connected, otherwise the
  // leftmost one.
  readonly property string mainMonitorName: {
    var screens = Quickshell.screens.slice().sort(function(a, b) { return a.x !== b.x ? a.x - b.x : a.y - b.y })
    var names = screens.map(function(scr) { return String(scr.name) })
    var configured = root.settings.mainMonitor
    if (configured && names.indexOf(configured) !== -1) return configured
    return names.length > 0 ? names[0] : ""
  }

  readonly property var targetScreens: {
    var all = Quickshell.screens
    var wanted = root.settings.monitors
    if (wanted === "main") return all.filter(function(scr) { return String(scr.name) === root.mainMonitorName })
    if (!Array.isArray(wanted)) return all
    var picked = all.filter(function(scr) { return wanted.indexOf(String(scr.name)) !== -1 })
    // Never leave the user without a dock because a chosen monitor is unplugged.
    return picked.length > 0 ? picked : all
  }

  function setMonitorMode(mode) {
    if (mode === "custom") {
      var current = root.targetScreens.map(function(scr) { return String(scr.name) })
      root.updateSettings({ monitors: current })
    } else {
      root.updateSettings({ monitors: mode })
    }
  }

  // The user's name for an output, falling back to the output name itself.
  function monitorLabel(name) {
    return root.settings.monitorNames[String(name)] || String(name)
  }

  function setMonitorName(name, label) {
    var next = Model.cloneJson(root.settings.monitorNames) || {}
    label = String(label || "").trim()
    if (label.length > 0) next[name] = label
    else delete next[name]
    if (JSON.stringify(next) !== JSON.stringify(root.settings.monitorNames)) root.updateSettings({ monitorNames: next })
  }

  // Custom mode: toggle one monitor, keeping at least one selected.
  function toggleMonitor(name) {
    var current = Array.isArray(root.settings.monitors)
      ? root.settings.monitors.slice()
      : root.targetScreens.map(function(scr) { return String(scr.name) })
    var idx = current.indexOf(name)
    if (idx === -1) current.push(name)
    else if (current.length > 1) current.splice(idx, 1)
    else return
    root.updateSettings({ monitors: current })
  }

  Variants {
    model: root.targetScreens
    delegate: DockWindow {
      dock: root
    }
  }

  // ------------------------------------------------------------------ IPC

  IpcHandler {
    target: "dock"
    function reveal(): string { root.peekSerial++; return "ok" }
    function setPosition(position: string): string { root.updateSettings({ position: position }); return "ok" }
    function setAlign(align: string): string { root.updateSettings({ align: align }); return "ok" }
    function setFullWidth(enabled: bool): string { root.updateSettings({ fullWidth: enabled }); return "ok" }
    function setIconSize(size: int): string { root.updateSettings({ iconSize: size }); return "ok" }
    function setMonitors(mode: string): string {
      // "all", "main", or a comma-separated list of output names.
      if (mode === "all" || mode === "main") root.updateSettings({ monitors: mode })
      else root.updateSettings({ monitors: mode.split(",").map(function(n) { return n.trim() }).filter(function(n) { return n.length > 0 }) })
      return "ok"
    }
    function setMainMonitor(name: string): string { root.updateSettings({ mainMonitor: name }); return "ok" }
    function setMonitorName(monitor: string, name: string): string { root.setMonitorName(monitor, name); return "ok" }
    function newWorkspace(monitor: string): string { root.newWorkspace(monitor); return "ok" }
    function setIconStyle(style: string): string { root.updateSettings({ iconStyle: style }); return "ok" }
    function setBorder(enabled: bool): string { root.updateSettings({ border: enabled }); return "ok" }
    function setAutoHide(mode: string): string { root.updateSettings({ autoHide: mode }); return "ok" }
    function pin(desktopId: string): string { root.pin(desktopId); return "ok" }
    function unpin(desktopId: string): string { root.unpin(desktopId); return "ok" }
    function settings(): string { return JSON.stringify(root.settings) }
    function closePopups(): string { root.popupRequested("", ""); return "ok" }
    function openSettings(): string { root.popupRequested("settings", ""); return "ok" }
    function showWindows(appKey: string): string { root.popupRequested("picker", appKey); return "ok" }
    function showMenu(appKey: string): string { root.popupRequested("menu", appKey); return "ok" }
    function ping(): string { return "ok" }
  }

  Component.onCompleted: iconIndexScan.running = true
}
