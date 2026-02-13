#!/usr/bin/env bash
set -euo pipefail

# Fix script for Alder Lake-N mini laptops with ES8336/ES8326 audio codec on Ubuntu.
# Safe to run multiple times.

if [[ "${1:-}" == "--help" ]]; then
  cat <<'USAGE'
Usage: ./fix-mini-laptop-audio.sh [--reboot]

What it does:
1) Backs up and disables conflicting audio modprobe overrides.
2) Removes old grub dmic override if present.
3) Forces SOF DSP + ES8336 SSP0 topology.
4) Rebuilds grub and initramfs.
5) Resets user PipeWire/Pulse/WirePlumber state.
6) Restarts user audio services.

Optional:
  --reboot   Reboot automatically at the end.
USAGE
  exit 0
fi

DO_REBOOT=0
if [[ "${1:-}" == "--reboot" ]]; then
  DO_REBOOT=1
fi

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR="/etc/modprobe.d/disabled-audio-overrides-${TS}"

need_sudo() {
  if ! sudo -n true 2>/dev/null; then
    echo "This script needs sudo. You may be prompted for your password."
  fi
}

backup_if_exists() {
  local f="$1"
  if [[ -f "$f" ]]; then
    sudo mv "$f" "$BACKUP_DIR/"
    echo "Moved: $f -> $BACKUP_DIR"
  fi
}

backup_user_dir() {
  local d="$1"
  if [[ -e "$d" ]]; then
    mv "$d" "${d}.bak.${TS}"
    echo "Backed up: $d -> ${d}.bak.${TS}"
  fi
}

echo "[1/7] Preparing..."
need_sudo
sudo mkdir -p "$BACKUP_DIR"

# Known conflicting files from prior manual attempts.
CONFLICT_FILES=(
  /etc/modprobe.d/alsa-base.conf
  /etc/modprobe.d/alsa-force-hda.conf
  /etc/modprobe.d/es8316-audio.conf
  /etc/modprobe.d/sof-hda.conf
)

echo "[2/7] Disabling conflicting modprobe overrides..."
for f in "${CONFLICT_FILES[@]}"; do
  backup_if_exists "$f"
done

# Remove stale force file if present; we rewrite it cleanly.
if [[ -f /etc/modprobe.d/es8336-force.conf ]]; then
  backup_if_exists /etc/modprobe.d/es8336-force.conf
fi

echo "[3/7] Writing ES8336 SOF force config..."
sudo tee /etc/modprobe.d/es8336-force.conf >/dev/null <<'CONF'
# Force SOF DSP path for Alder Lake-N + ES8336/ES8326 internal codec
options snd-intel-dspcfg dsp_driver=3
# Mini-laptop boards commonly wire ES8336 on SSP0
options snd-sof-pci tplg_filename=sof-adl-es8336-ssp0.tplg
CONF

# Keep perms standard.
sudo chmod 0644 /etc/modprobe.d/es8336-force.conf

echo "[4/7] Cleaning grub cmdline override..."
if [[ -f /etc/default/grub ]]; then
  sudo sed -i 's/ snd_hda_intel\.dmic_detect=0//g' /etc/default/grub
fi

echo "[5/7] Rebuilding grub and initramfs..."
sudo update-grub
sudo update-initramfs -u

echo "[6/7] Resetting user audio state..."
# Old user ALSA override can break discovery/routing.
if [[ -f "$HOME/.asoundrc" ]]; then
  mv "$HOME/.asoundrc" "$HOME/.asoundrc.bak.${TS}"
  echo "Backed up: $HOME/.asoundrc -> $HOME/.asoundrc.bak.${TS}"
fi

# Reset user-space audio state/config to clear stale sockets/profiles.
backup_user_dir "$HOME/.config/pulse"
backup_user_dir "$HOME/.cache/pipewire"
backup_user_dir "$HOME/.local/state/wireplumber"
backup_user_dir "$HOME/.config/pipewire"
backup_user_dir "$HOME/.config/wireplumber"

unset PULSE_SERVER || true
unset PIPEWIRE_REMOTE || true
export XDG_RUNTIME_DIR="/run/user/$(id -u)"

systemctl --user stop wireplumber pipewire-pulse pipewire 2>/dev/null || true
systemctl --user daemon-reload
systemctl --user start pipewire pipewire-pulse wireplumber

echo "[7/7] Verifying current kernel-side audio device list..."
if command -v aplay >/dev/null 2>&1; then
  aplay -l || true
fi

echo
echo "Done. A reboot is required for kernel module/initramfs changes to take effect."
if [[ "$DO_REBOOT" -eq 1 ]]; then
  echo "Rebooting now..."
  sudo reboot
else
  echo "Run: sudo reboot"
fi
