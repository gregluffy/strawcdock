# strawcdock

Themed application dock for the COSMIC desktop (Pop!_OS 24.04+/26.04),
built on [Quickshell](https://quickshell.org). A port of
[straw.dock](https://github.com/gregluffy/strawdock) (the Omarchy/Hyprland dock).

- Pinned apps plus running apps. Click to launch or focus; with 2+ windows,
  click opens a window picker. Middle-click: new window. Right-click: window
  list, desktop actions, pin/unpin, close. Scroll: cycle windows. Drag pinned
  icons to reorder.
- New-workspace button: jumps to an empty workspace on that monitor
  (middle-click picks the monitor).
- Session button: COSMIC's own log out / restart / shut down dialogs.
- App-grid button opens the COSMIC App Library.
- Colors, accent, corner radius and dark/light mode follow the COSMIC theme live.
- Right-click the dock background for settings.

## How it works

Quickshell only knows the wlroots window protocol, which COSMIC doesn't speak,
so the dock talks to the compositor through a tiny C helper,
`helper/strawc-cosmic.c`. It binds `ext_foreign_toplevel_list_v1`,
`zcosmic_toplevel_info_v1`/`zcosmic_toplevel_manager_v1` and
`ext_workspace_manager_v1`, prints a JSON snapshot of windows / workspaces /
outputs on every change, and takes commands (`activate`, `close`,
`minimize`, `workspace`, `newworkspace`) on stdin.

Not supported yet: live window previews in the picker (needs toplevel capture
support in Quickshell for `ext_image_copy_capture`), urgent-window hints
(COSMIC doesn't expose urgency).

## Install

Build dependencies (Pop!_OS / Ubuntu / Debian):

```
sudo apt install cmake ninja-build qt6-base-dev qt6-base-private-dev qt6-declarative-dev \
  qt6-declarative-private-dev qt6-wayland-dev qt6-wayland-private-dev qt6-shadertools-dev \
  qt6-svg-dev spirv-tools libcli11-dev libwayland-dev wayland-protocols libdrm-dev libgbm-dev \
  libjemalloc-dev libpipewire-0.3-dev libglib2.0-dev \
  qml6-module-qtquick-effects qml6-module-qt-labs-folderlistmodel qml6-module-qtquick-shapes
```

Quickshell isn't packaged, so build it into `~/.local`:

```
git clone https://git.outfoxxed.me/quickshell/quickshell.git && cd quickshell
git checkout v0.3.2
cmake -GNinja -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX=$HOME/.local \
  -DCRASH_HANDLER=OFF -DSERVICE_GREETD=OFF -DBLUETOOTH=OFF -DNETWORK=OFF -DI3=OFF \
  -DSCREENCOPY=OFF -DHYPRLAND=OFF -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF
cmake --build build && cmake --install build
```

Then the dock:

```
./install.sh --nerd-font   # builds the helper, links ~/.config/quickshell/strawcdock,
                           # enables autostart, installs JetBrainsMono Nerd Font
strawcdock                 # start / restart
strawcdock-stop            # stop
./install.sh --uninstall
```

The line icon style and menu glyphs need a Nerd Font (`--nerd-font`).

Turn off COSMIC's built-in dock (Settings → Desktop → Dock) so there aren't two.

## Settings

`~/.config/strawcdock/config.json` (hot-reloads on save; the settings popup
writes it too). Same keys as straw.dock: `position`, `align`, `fullWidth`,
`iconSize`, `magnification`, `magnifyScale`, `autoHide` (`never`, `smart`,
`always`), `windowScope`, `showLauncher`, `showNewWorkspace`, `showRunning`,
`showSession`, `border`, `iconStyle` (`original`, `mono`, `line`), `monitors`,
`mainMonitor`, `monitorNames`, `opacity`, `margin`, `pinned` (desktop ids).

Custom icons for the mono/line styles: `~/.config/strawcdock/dock-icons/<desktop-id or app-id>.svg|png`.

## IPC

```
qs -c strawcdock ipc call dock reveal
qs -c strawcdock ipc call dock setPosition left|bottom|right
qs -c strawcdock ipc call dock setAutoHide never|smart|always
qs -c strawcdock ipc call dock pin <desktop-id>
qs -c strawcdock ipc show     # everything available
```

## License

MIT, see [LICENSE](LICENSE).
