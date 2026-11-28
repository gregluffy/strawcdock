#!/usr/bin/env bash
# Install strawcdock for the current user (no root needed once the build
# dependencies are installed). Re-run after `git pull` to update.
#
#   ./install.sh              build the helper, link the config, enable autostart
#   ./install.sh --no-autostart
#   ./install.sh --nerd-font  also download JetBrainsMono Nerd Font to ~/.local/share/fonts
#   ./install.sh --uninstall
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
qs_link="$config_home/quickshell/strawcdock"
bin_dir="$HOME/.local/bin"
autostart="$config_home/autostart/strawcdock.desktop"

autostart_on=1
nerd_font=0
for arg in "$@"; do
  case $arg in
    --no-autostart) autostart_on=0 ;;
    --nerd-font) nerd_font=1 ;;
    --uninstall)
      "$bin_dir/strawcdock-stop" 2>/dev/null || true
      rm -f "$qs_link" "$bin_dir/strawcdock" "$bin_dir/strawcdock-stop" "$autostart"
      echo "strawcdock removed (settings kept in $config_home/strawcdock)."
      exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

command -v qs >/dev/null || command -v quickshell >/dev/null || [[ -x $bin_dir/qs ]] || {
  echo "Quickshell (qs) not found. Build it first, see README.md." >&2; exit 1; }

echo ":: building helper"
make -s -C "$here/helper"
mkdir -p "$here/bin"
install -m755 "$here/helper/build/strawc-cosmic" "$here/bin/strawc-cosmic"

echo ":: linking $qs_link -> $here"
mkdir -p "$(dirname "$qs_link")"
if [[ -e $qs_link && ! -L $qs_link ]]; then
  echo "$qs_link exists and is not a symlink, leaving it alone" >&2; exit 1
fi
ln -sfn "$here" "$qs_link"

mkdir -p "$bin_dir"
install -m755 "$here/strawcdock" "$bin_dir/strawcdock"
cat > "$bin_dir/strawcdock-stop" <<'STOP'
#!/bin/sh
QS="$(command -v qs || command -v quickshell || echo "$HOME/.local/bin/qs")"
exec "$QS" kill -c strawcdock
STOP
chmod 755 "$bin_dir/strawcdock-stop"

mkdir -p "$config_home/strawcdock"
[[ -f $config_home/strawcdock/config.json ]] || echo '{}' > "$config_home/strawcdock/config.json"

if (( autostart_on )); then
  mkdir -p "$(dirname "$autostart")"
  # Absolute path: COSMIC runs autostart entries through
  # systemd-xdg-autostart-generator, which doesn't expand $HOME in Exec=.
  sed "s|^Exec=.*|Exec=$bin_dir/strawcdock|" "$here/strawcdock.desktop" > "$autostart"
  chmod 644 "$autostart"
  echo ":: autostart enabled ($autostart)"
fi

if (( nerd_font )) && fc-list : family 2>/dev/null | grep -i "Nerd Font" >/dev/null; then
  echo ":: a Nerd Font is already installed"
elif (( nerd_font )); then
  echo ":: installing JetBrainsMono Nerd Font"
  fonts="$HOME/.local/share/fonts/JetBrainsMonoNerd"
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/font.tar.xz" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz
  mkdir -p "$fonts"
  tar -xJf "$tmp/font.tar.xz" -C "$fonts" --wildcards '*.ttf'
  rm -rf "$tmp"
  fc-cache -f "$fonts" >/dev/null
fi

echo ":: done. Start it now with: strawcdock"
