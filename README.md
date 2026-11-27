# strawcdock

A themed application dock for the **COSMIC desktop** (Pop!_OS 24.04 / 26.04 and
other COSMIC installs on Debian/Ubuntu), built on [Quickshell](https://quickshell.org).
It's the COSMIC port of [straw.dock](https://github.com/gregluffy/strawdock), the
dock for Omarchy/Hyprland.

- Pinned apps plus running apps. **Click** to launch or focus; with 2+ windows,
  click opens a window picker. **Middle-click**: new window. **Right-click**:
  window list, desktop actions, pin/unpin, close. **Scroll**: cycle windows.
  **Drag** pinned icons to reorder.
- **New-workspace button**: jumps to an empty workspace on that monitor
  (middle-click to pick the monitor).
- **App-grid button** opens the COSMIC App Library; optional **session button**
  uses COSMIC's own log out / restart / shut down dialogs.
- Follows your COSMIC theme live: accent, background, corner radius, dark/light.
- Auto-hide (off / smart / always), magnification, three icon styles
  (original, mono, line), left/bottom/right, per-monitor placement.
- **Right-click the dock background** for settings.

## Install

You need a COSMIC session (Wayland). Then:

```sh
git clone https://github.com/gregluffy/strawcdock.git ~/strawcdock
cd ~/strawcdock
./setup.sh --disable-cosmic-dock
```

That's it. The script asks for your password once (for `apt`) and takes a few
minutes the first time, mostly to compile Quickshell. The dock starts right
away and at every login.

Keep the cloned folder: the dock runs from it, and you update from it.

### What `setup.sh` does

1. Installs the build tools and Qt 6 development packages with `apt`.
2. Downloads [Quickshell](https://quickshell.org) (pinned to a tested
   version) and builds it into `~/.local` (no system files are touched). It's
   not packaged for Debian/Ubuntu/Pop yet, so it has to be built.
3. Builds the small `strawc-cosmic` helper that talks to the COSMIC compositor.
4. Links the dock into `~/.config/quickshell/strawcdock`, adds the
   `strawcdock` / `strawcdock-stop` commands to `~/.local/bin`, and an
   autostart entry.
5. Installs JetBrainsMono Nerd Font into `~/.local/share/fonts` if you have no
   Nerd Font (the menus and the "line" icon style use its glyphs).
6. With the options below, adjusts the COSMIC panel (after backing up its settings).

Options (`./setup.sh --help`):

| option | |
|---|---|
| `--disable-cosmic-dock` | turn off COSMIC's built-in dock, so you don't have two |
| `--panel-top` | move COSMIC's panel to the top edge, like Omarchy's bar |
| `--no-nerd-font` | skip the Nerd Font download |
| `--no-autostart` | don't start the dock at login |
| `--skip-deps` | don't run `apt` (you've installed the dependencies yourself) |
| `--rebuild-quickshell` | force a Quickshell rebuild |
| `--force` | run even if this doesn't look like a COSMIC session |

COSMIC panel settings that the script changes are backed up to
`~/.local/share/strawcdock/backup-<date>/` first.

## COSMIC's built-in dock

Pop!_OS ships with its own dock at the bottom of the screen. Turn it off so it
doesn't sit underneath strawcdock. Any of these works:

- **Settings → Desktop → Dock**, switch it off, or
- run `./setup.sh --disable-cosmic-dock` (it removes `"Dock"` from
  `~/.config/cosmic/com.system76.CosmicPanel/v1/entries`).

To bring it back, switch it on again in Settings.

### An Omarchy-like layout

With the dock at the bottom, the COSMIC panel works best at the top as a bar:

- `./setup.sh --panel-top`, or **Settings → Desktop → Panel → Position → Top**.
- In **Settings → Desktop → Panel → Configure applets**, you can drop the
  panel's own app list (the dock does that now) and arrange e.g. workspaces on
  the left, the clock in the center and status icons on the right.

## Update

```sh
cd ~/strawcdock
git pull
./setup.sh
```

Re-running is safe; it only rebuilds what changed. **Re-run it after a system
upgrade that updates Qt** too: Quickshell is tied to the exact Qt version it
was built with, and `setup.sh` notices the new version and rebuilds it.

## Use

| | |
|---|---|
| start / restart | `strawcdock` |
| stop | `strawcdock-stop` |
| settings | right-click the dock background, or edit `~/.config/strawcdock/config.json` |
| logs | `qs log -c strawcdock` |

### Settings file

`~/.config/strawcdock/config.json` hot-reloads on save (the settings popup
writes the same file):

| key | default | values |
|---|---|---|
| `position` | `"bottom"` | `bottom`, `left`, `right` |
| `align` | `"center"` | `start`, `center`, `end` |
| `fullWidth` | `false` | stretch along the whole screen edge |
| `iconSize` | `48` | 24–128 |
| `magnification` / `magnifyScale` | `false` / `1.6` | zoom icons under the pointer |
| `autoHide` | `"smart"` | `never` (windows make room), `smart` (hide when a window touches it), `always` |
| `windowScope` | `"all"` | `all`, `monitor`, `workspace` |
| `showLauncher` / `showNewWorkspace` / `showRunning` / `showSession` | `true` / `true` / `true` / `false` | |
| `border` | `true` | |
| `iconStyle` | `"original"` | `original`, `mono`, `line` |
| `monitors` | `"all"` | `"all"`, `"main"`, or `["DP-1", ...]` |
| `mainMonitor` | `""` | output used for `"main"` (empty = leftmost) |
| `monitorNames` | `{}` | friendly names, e.g. `{ "DP-1": "Left" }` |
| `opacity` / `margin` | `0.92` / `8` | |
| `pinned` | COSMIC Terminal, Files, Firefox, Text Editor, Store, Settings | desktop ids |

Custom icons for the mono/line styles: put an SVG/PNG named after the app's
desktop id or app id in `~/.config/strawcdock/dock-icons/` (or right-click the
app → **Custom icon…**).

### IPC

```sh
qs -c strawcdock ipc show                        # everything available
qs -c strawcdock ipc call dock reveal
qs -c strawcdock ipc call dock setPosition left
qs -c strawcdock ipc call dock setAutoHide never
qs -c strawcdock ipc call dock pin firefox
```

Handy as COSMIC keyboard shortcuts (Settings → Input Devices → Keyboard →
Keyboard Shortcuts → Custom).

## Troubleshooting

- **I don't see the dock.** With `autoHide: "smart"` it hides while a window
  touches it; move the pointer to the screen edge, or run
  `qs -c strawcdock ipc call dock reveal`. Fullscreen windows cover it.
- **Boxes instead of icons in menus.** No Nerd Font: run `./setup.sh` without
  `--no-nerd-font`.
- **It stopped starting after a system update.** Run `./setup.sh` again
  (Qt was probably upgraded).
- Check `qs log -c strawcdock` for errors.

## Uninstall

```sh
cd ~/strawcdock
./install.sh --uninstall          # stops the dock, removes the links and autostart
rm -f ~/.local/bin/quickshell ~/.local/bin/qs ~/.local/share/applications/org.quickshell.desktop
rm -rf ~/.config/strawcdock ~/.local/share/strawcdock   # settings and backups
```

Then turn COSMIC's dock back on in **Settings → Desktop → Dock**, and delete
the cloned folder. The apt packages stay installed; remove them with `apt` if
you don't need them.

## How it works

Quickshell only speaks the wlroots window-management protocol, which COSMIC
doesn't implement, so the dock talks to the compositor through a tiny C helper,
[`helper/strawc-cosmic.c`](helper/strawc-cosmic.c). It binds
`ext_foreign_toplevel_list_v1`, `zcosmic_toplevel_info_v1`,
`zcosmic_toplevel_manager_v1` and `ext_workspace_manager_v1`, prints a JSON
snapshot of windows, workspaces and outputs whenever something changes, and
takes commands (`activate`, `close`, `minimize`, `workspace`, `newworkspace`)
on stdin.

**Not supported yet:** live window previews in the picker (Quickshell can't
capture COSMIC windows yet) and urgent-window highlights (COSMIC doesn't report
them).

## License

MIT, see [LICENSE](LICENSE).
