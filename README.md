# Mini Laptop Audio Fix (Ubuntu)

This repo/script fixes audio on some generic Intel Alder Lake-N mini laptops where:

- `aplay` shows `no soundcards found`, or
- only HDMI devices appear, or
- internal speaker/headphone output is missing in Settings.

It targets machines using the `ES8336/ES8326` codec with SOF (`sof-essx8336`).

## Script

- `fix-mini-laptop-audio.sh`

## What It Does

1. Backs up and disables conflicting audio overrides in `/etc/modprobe.d`.
2. Forces SOF DSP + ES8336 topology (`ssp0`):
   - `options snd-intel-dspcfg dsp_driver=3`
   - `options snd-sof-pci tplg_filename=sof-adl-es8336-ssp0.tplg`
3. Removes stale GRUB override `snd_hda_intel.dmic_detect=0`.
4. Runs `update-grub` and `update-initramfs -u`.
5. Backs up/removes stale user audio configs/state:
   - `~/.asoundrc`
   - `~/.config/pulse`
   - `~/.cache/pipewire`
   - `~/.local/state/wireplumber`
   - `~/.config/pipewire`
   - `~/.config/wireplumber`
6. Restarts user PipeWire/WirePlumber services.

## Usage

```bash
chmod +x fix-mini-laptop-audio.sh
./fix-mini-laptop-audio.sh
sudo reboot
```

Auto-reboot mode:

```bash
./fix-mini-laptop-audio.sh --reboot
```

## Verify After Reboot

```bash
aplay -l
cat /proc/asound/cards
```

Expected (or similar):

- card name contains `sof-essx8336`
- playback device `0: ES8336`

## Notes

- The script is idempotent and safe to re-run.
- It creates timestamped backups for both system and user config changes.
- If your shell aliases `grep` to `rg`, use `/bin/grep` when following grep-based diagnostics.

## Troubleshooting

If speaker/jack still do not appear but `aplay -l` shows `sof-essx8336`, restart user audio services:

```bash
systemctl --user restart pipewire pipewire-pulse wireplumber
```

Then check:

```bash
pactl info
pactl list cards short
pactl list sinks short
```

If needed, log out and log back in once to refresh the desktop user session.
