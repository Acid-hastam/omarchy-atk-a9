# ATK Dragonfly A9 — Omarchy Shell Plugin

A native [Omarchy](https://omarchy.org/) bar widget, control panel, and CLI (`atk-a9-ctl`) for **ATK Dragonfly A9** wireless gaming mice (and compatible COMPX `0xFF02` mice/receivers) on Linux.

![ATK Dragonfly A9 Omarchy Plugin Preview](preview.png)

## Features

- **Top Bar Icon:** Compact mouse status icon in the bar with live hover tooltip (model, active DPI, polling rate, battery %). Right-click to cycle DPI stages.
- **DPI Stages:** 1–8 stages (`100–18,000 DPI` in `50 DPI` steps), slider + `-50/+50` fine tuning, and per-stage LED colors.
- **Polling Rate:** `125 / 250 / 500 / 1000 Hz` (up to `8000 Hz` when supported by receiver/cable).
- **Sensor & Performance:** Performance mode (`Low power` / `Competitive`), Lift-off distance (`0.7 / 1.0 / 2.0 mm`), `Motion Sync`, `Ripple Control`, and `Angle Snapping`.
- **Power & Lighting:** Sleep timer (`30s–30m`), click debounce (`0–20 ms`), and DPI LED mode (`Off` / `Steady` / `Breathing`).
- **Buttons:** Remap all 6 mouse buttons with Left-Click lockout protection and reset to defaults.
- **Bilingual UI:** Automatic English and Persian (`fa`, RTL) translations via Omarchy's language selector.

## Installation

### Via Omarchy CLI

```bash
omarchy plugin add https://github.com/Acid-hastam/omarchy-atk-a9 --enable
omarchy bar put local.atk-a9 --section right
```

### Manual Installation

```bash
mkdir -p ~/.config/omarchy/plugins
cp -r . ~/.config/omarchy/plugins/local.atk-a9
chmod +x ~/.config/omarchy/plugins/local.atk-a9/bin/atk-a9-ctl
omarchy plugin validate ~/.config/omarchy/plugins/local.atk-a9
omarchy plugin enable local.atk-a9
omarchy bar put local.atk-a9 --section right
omarchy restart shell
```

If `/dev/hidraw*` permission is denied (e.g. wired USB mode), click **Grant device access** in the panel or install the udev rule manually:

```bash
sudo install -m 0644 udev/70-atk-a9.rules /etc/udev/rules.d/70-atk-a9.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hidraw
```

## CLI Usage

```bash
./bin/atk-a9-ctl status --json
./bin/atk-a9-ctl dpi stage 2
./bin/atk-a9-ctl dpi set 2 1600
./bin/atk-a9-ctl rate 1000
./bin/atk-a9-ctl lod 1.0
./bin/atk-a9-ctl set motion-sync on
```
