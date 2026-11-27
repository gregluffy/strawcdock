#!/usr/bin/env bash
# strawcdock setup for Pop!_OS / COSMIC (and other Debian/Ubuntu COSMIC installs).
#
# Installs the build dependencies (apt, asks for sudo), builds Quickshell into
# ~/.local, builds and installs the dock, and starts it. Safe to re-run: it
# updates the dock and only rebuilds Quickshell when needed (new pinned
# version, or the system's Qt was upgraded).
#
#   ./setup.sh                        install / update
#   ./setup.sh --disable-cosmic-dock  also turn off COSMIC's built-in dock
#   ./setup.sh --panel-top            also move COSMIC's panel to the top edge
#   ./setup.sh --help                 all options
set -euo pipefail

QS_VERSION="v0.3.2"
QS_REPO="https://git.outfoxxed.me/quickshell/quickshell.git"
QS_MIRROR="https://github.com/quickshell-mirror/quickshell.git"

here="$(cd "$(dirname "$0")" && pwd)"
prefix="$HOME/.local"
state_dir="${XDG_DATA_HOME:-$HOME/.local/share}/strawcdock"
cosmic_dir="${XDG_CONFIG_HOME:-$HOME/.config}/cosmic"
qs_src="$here/deps/quickshell"

disable_dock=0
panel_top=0
nerd_font=1
autostart=1
skip_deps=0
force_rebuild=0
force=0

usage() {
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Options:
  --disable-cosmic-dock   turn off COSMIC's built-in dock (backs up the config first)
  --panel-top             move COSMIC's panel to the top edge, like Omarchy's bar
  --no-nerd-font          don't download JetBrainsMono Nerd Font (menu/line icons need a Nerd Font)
  --no-autostart          don't start the dock at login
  --skip-deps             don't run apt (you installed the dependencies yourself)
  --rebuild-quickshell    rebuild Quickshell even if it looks up to date
  --force                 continue even if this doesn't look like a COSMIC session
EOF
}

for arg in "$@"; do
  case $arg in
    --disable-cosmic-dock) disable_dock=1 ;;
    --panel-top) panel_top=1 ;;
    --no-nerd-font) nerd_font=0 ;;
    --no-autostart) autostart=0 ;;
    --skip-deps) skip_deps=1 ;;
    --rebuild-quickshell) force_rebuild=1 ;;
    --force) force=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1;32m::\033[0m \033[1m%s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------ checks

[[ $EUID -ne 0 ]] || die "run this as your normal user, not with sudo (it asks for sudo when needed)"
command -v apt-get >/dev/null || (( skip_deps )) || die "apt-get not found: this script is for Debian/Ubuntu-based systems (try --skip-deps)"

if [[ ${XDG_CURRENT_DESKTOP:-} != *COSMIC* ]] && ! command -v cosmic-comp >/dev/null; then
  (( force )) || die "this doesn't look like a COSMIC desktop. strawcdock needs COSMIC's compositor (use --force to continue anyway)"
  warn "not a COSMIC session, continuing because of --force"
fi

# ------------------------------------------------------------ dependencies

deps=(
  # toolchain
  build-essential cmake ninja-build pkg-config git curl ca-certificates fontconfig
  # Quickshell build
  qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev
  qt6-wayland-dev qt6-wayland-private-dev qt6-shadertools-dev spirv-tools
  libcli11-dev libwayland-dev wayland-protocols libdrm-dev
  # runtime QML modules / plugins the dock uses
  qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-effects
  qml6-module-qtquick-controls qml6-module-qtquick-templates qml6-module-qtquick-layouts
  qml6-module-qt-labs-folderlistmodel qml6-module-qtqml-workerscript qt6-svg-plugins
)

if (( ! skip_deps )); then
  missing=()
  for p in "${deps[@]}"; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "ok installed" || missing+=("$p")
  done
  if (( ${#missing[@]} )); then
    step "Installing ${#missing[@]} packages with apt (asks for your password)"
    echo "${missing[*]}" | fold -s -w 78
    sudo apt-get update
    sudo apt-get install -y --no-install-recommends "${missing[@]}"
  else
    step "Dependencies already installed"
  fi
fi

# --------------------------------------------------------------- Quickshell

qt_version="$(pkg-config --modversion Qt6Core 2>/dev/null || echo unknown)"
stamp_file="$state_dir/quickshell.stamp"
want_stamp="$QS_VERSION qt-$qt_version"
have_stamp="$(cat "$stamp_file" 2>/dev/null || true)"

if (( force_rebuild )) || [[ ! -x $prefix/bin/quickshell ]] || [[ $have_stamp != "$want_stamp" ]]; then
  step "Building Quickshell $QS_VERSION against Qt $qt_version (a few minutes)"
  if [[ ! -d $qs_src/.git ]]; then
    mkdir -p "$(dirname "$qs_src")"
    git clone --quiet "$QS_REPO" "$qs_src" 2>/dev/null || git clone --quiet "$QS_MIRROR" "$qs_src"
  fi
  git -C "$qs_src" fetch --quiet --tags origin || warn "could not fetch Quickshell updates, using the local copy"
  git -C "$qs_src" -c advice.detachedHead=false checkout --quiet "$QS_VERSION"

  # Only what the dock needs: Wayland + layer shell. Everything else is off,
  # which keeps the dependency list short.
  rm -rf "$qs_src/build"
  cmake -S "$qs_src" -B "$qs_src/build" -GNinja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DDISTRIBUTOR="strawcdock setup.sh" \
    -DUSE_JEMALLOC=OFF -DCRASH_HANDLER=OFF -DX11=OFF -DI3=OFF \
    -DHYPRLAND=OFF -DSCREENCOPY=OFF \
    -DSERVICE_PIPEWIRE=OFF -DSERVICE_PAM=OFF -DSERVICE_POLKIT=OFF -DSERVICE_GREETD=OFF \
    -DBLUETOOTH=OFF -DNETWORK=OFF >/dev/null || die "configuring Quickshell failed (missing dependency?)"
  build_log="$state_dir/quickshell-build.log"
  mkdir -p "$state_dir"
  if ! cmake --build "$qs_src/build" >"$build_log" 2>&1; then
    tail -30 "$build_log" >&2
    die "Quickshell failed to build (full log: $build_log)"
  fi
  cmake --install "$qs_src/build" >/dev/null
  mkdir -p "$state_dir"
  echo "$want_stamp" > "$stamp_file"
else
  step "Quickshell $QS_VERSION already built for Qt $qt_version"
fi

# ------------------------------------------------------------------- dock

step "Installing strawcdock"
install_args=()
(( nerd_font )) && install_args+=(--nerd-font)
(( autostart )) || install_args+=(--no-autostart)
QS="$prefix/bin/qs" "$here/install.sh" "${install_args[@]}"

# ------------------------------------------------------ COSMIC panel tweaks

backup_dir=""
backup() {
  if [[ -z $backup_dir ]]; then
    backup_dir="$state_dir/backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup_dir"
  fi
  [[ -e $1 ]] && cp -a "$1" "$backup_dir/"
}

entries="$cosmic_dir/com.system76.CosmicPanel/v1/entries"
# Panels COSMIC shows: the user's list, else the system default.
panel_entries() {
  cat "$entries" 2>/dev/null || cat /usr/share/cosmic/com.system76.CosmicPanel/v1/entries 2>/dev/null || echo '["Panel","Dock"]'
}

if (( disable_dock )); then
  current="$(panel_entries)"
  if grep -q '"Dock"' <<<"$current"; then
    step "Turning off COSMIC's built-in dock"
    backup "$cosmic_dir/com.system76.CosmicPanel"
    names=$(grep -o '"[^"]*"' <<<"$current" | { grep -vx '"Dock"' || true; } | paste -sd, -)
    mkdir -p "$(dirname "$entries")"
    printf '[%s]' "$names" > "$entries"
  else
    step "COSMIC's built-in dock is already off"
  fi
fi

if (( panel_top )); then
  anchor="$cosmic_dir/com.system76.CosmicPanel.Panel/v1/anchor"
  if [[ "$(cat "$anchor" 2>/dev/null)" != "Top" ]]; then
    step "Moving the COSMIC panel to the top"
    backup "$cosmic_dir/com.system76.CosmicPanel.Panel"
    mkdir -p "$(dirname "$anchor")"
    printf 'Top' > "$anchor"
  fi
fi

[[ -n $backup_dir ]] && echo "   previous COSMIC panel settings saved in $backup_dir"

# ------------------------------------------------------------------ start

step "Starting the dock"
"$prefix/bin/strawcdock" >/dev/null 2>&1 || warn "could not start it, try running: $prefix/bin/strawcdock"

cat <<EOF

Done. strawcdock is running$( (( autostart )) && echo " and starts at login" ).
  restart:   strawcdock
  stop:      strawcdock-stop
  settings:  right-click the dock background, or edit ~/.config/strawcdock/config.json
EOF
if [[ ":$PATH:" != *":$prefix/bin:"* ]]; then
  echo "  note: $prefix/bin isn't on your PATH yet; log out and back in (or use the full path)."
fi
if (( ! disable_dock )) && grep -q '"Dock"' <<<"$(panel_entries)"; then
  echo "  tip: COSMIC's own dock is still on. Settings → Desktop → Dock, or re-run with --disable-cosmic-dock."
fi
