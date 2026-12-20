# ATK Dragonfly A9

A native [Omarchy](https://omarchy.org/) shell bar widget, control panel, and pure-Python HID CLI (`atk-a9-ctl`) for **ATK Dragonfly A9** wireless gaming mice (and compatible COMPX `0xFF02` NearLink receivers) on Linux.

![ATK Dragonfly A9 Omarchy Plugin Preview](preview.png)

## Features

- **Top Bar Status Widget:** Shows a live mouse/charging icon directly on the bar, with percentage readout while wired charging and a compact hover tooltip (model, wired/wireless link, active DPI, polling rate, and battery %). Right-click to cycle DPI stages.
- **Instant Hotplug Detection:** Automatically refreshes when USB/HID devices are plugged in or unplugged (wired ⇄ 2.4G NearLink receiver) via Omarchy's `InputDevices` signal.
- **DPI Stages:** Configure 1–8 stages (`100–18,000 DPI` in `50 DPI` steps, or up to `42,000 DPI` on PAW3950Ultra models), with slider, `-50 / +50` fine-tuning, and per-stage LED colors.
- **Polling Rate:** `125 / 250 / 500 / 1000 Hz` (plus `2000 / 4000 / 8000 Hz` on supported Ultra models and receivers).
- **Sensor & Performance:** Switch between `Low power` and `Competitive` mode, lift-off distance (`0.7 / 1.0 / 2.0 mm`), `Motion Sync`, `Ripple Control`, and `Angle Snapping`.
- **Power & Lighting:** Sleep timer (`30 s – 30 min`), click debounce (`0 – 20 ms`), and DPI indicator LED mode (`Off` / `Steady` / `Breathing`).
- **Button Remapping:** Remap all 6 mouse buttons with Left-Click lockout protection and one-click reset to defaults.
- **Standalone CLI (`atk-a9-ctl`):** Full scriptable access to every setting, including JSON status output for automation or keybindings.
- **Bilingual UI:** Follows Omarchy's live language setting with built-in **English** and **Persian (`fa`, RTL)** translations.

## Supported Hardware

Supports COMPX `0xFF02` HID devices with USB vendor IDs `0x373B` and `0x3554`, including:

| Model | Sensor | DPI Range | Max Polling |
| --- | --- | --- | --- |
| ATK Dragonfly A9 | PAW3395SE | 100 – 18,000 | 1000 Hz |
| ATK Dragonfly A9 Plus | PAW3395 | 100 – 26,000 | 1000 Hz |
| ATK Dragonfly A9 Pro Max | PAW3395Ultra | 100 – 26,000 | 1000 Hz |
| ATK Dragonfly A9 Ultra | PAW3950Ultra | 10 – 42,000 | 8000 Hz |
| ATK Dragonfly A9 Ultimate | PAW3950Ultra | 10 – 42,000 | 8000 Hz |
| ATK Dragonfly A9 NB Ultra | PAW3950Ultra | 10 – 42,000 | 8000 Hz |

Other compatible COMPX `0xFF02` receivers/mice under those vendor IDs are detected automatically.

## Installation

### Via Omarchy CLI

```bash
omarchy plugin add https://github.com/Acid-hastam/omarchy-atk-a9 --enable
omarchy bar put io.github.acid-hastam.atk-a9 --section right
```

### Manual Installation

```bash
git clone https://github.com/Acid-hastam/omarchy-atk-a9 ~/.config/omarchy/plugins/io.github.acid-hastam.atk-a9
chmod +x ~/.config/omarchy/plugins/io.github.acid-hastam.atk-a9/bin/atk-a9-ctl
omarchy plugin validate ~/.config/omarchy/plugins/io.github.acid-hastam.atk-a9
omarchy plugin enable io.github.acid-hastam.atk-a9
omarchy bar put io.github.acid-hastam.atk-a9 --section right
omarchy restart shell
```

## Device Access (`udev` Rule)

If Linux denies access to `/dev/hidraw*` (common in wired USB mode), you can either:

1. Click **Grant device access** inside the panel (triggers a single `pkexec` prompt to install `udev/70-atk-a9.rules` to `/etc/udev/rules.d/70-atk-a9.rules` and reload `udev`), **or**
2. Install the rule manually:

```bash
sudo install -m 0644 udev/70-atk-a9.rules /etc/udev/rules.d/70-atk-a9.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hidraw
```

The rule only adds `TAG+="uaccess"` and `MODE="0660"` for vendor IDs `373b` and `3554` on the `hidraw` subsystem:

```udev
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="373b", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3554", TAG+="uaccess", MODE="0660"
```

## Removal

```bash
omarchy plugin remove io.github.acid-hastam.atk-a9
```

To also remove the optional `udev` rule if you installed it:

```bash
sudo rm -f /etc/udev/rules.d/70-atk-a9.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hidraw
```

## CLI Usage

```bash
./bin/atk-a9-ctl status
./bin/atk-a9-ctl status --json
./bin/atk-a9-ctl dpi stage 2
./bin/atk-a9-ctl dpi set 2 1600
./bin/atk-a9-ctl rate 1000
./bin/atk-a9-ctl lod 1.0
./bin/atk-a9-ctl debounce 4
./bin/atk-a9-ctl sleep 300
./bin/atk-a9-ctl set motion-sync on
./bin/atk-a9-ctl sensor-mode competitive
./bin/atk-a9-ctl led steady
./bin/atk-a9-ctl key 4 back
./bin/atk-a9-ctl reset-buttons
```

Run `./bin/atk-a9-ctl --help` for the complete list of subcommands and options.

## IPC

```bash
omarchy-shell io.github.acid-hastam.atk-a9 toggle
omarchy-shell io.github.acid-hastam.atk-a9 refresh
```

## External Dependencies

- **Python 3** (standard library only — no `pip` packages required) for `bin/atk-a9-ctl`
- **polkit (`pkexec`)** *(optional)* — only invoked when you explicitly click **Grant device access** inside the panel to install `udev/70-atk-a9.rules`

No network access, no background daemons, and no sudoers modifications are used. Per-device runtime lock files are created inside an owner-only directory (`$XDG_RUNTIME_DIR/atk-a9-ctl`, mode `0700`, lock files `0600`).

## Troubleshooting

- **Mouse shows asleep / disconnected:** Move or click the mouse to wake it from sleep, then press **Refresh** (or re-plug the receiver).
- **Permission denied in wired mode:** Install the `udev` rule described above and replug the cable.
- **Device busy:** Another `atk-a9-ctl` command is currently talking to the HID endpoint; retry after a moment.

## Security & Permissions Notice

Clicking **Grant device access** uses `pkexec` solely to copy `udev/70-atk-a9.rules` into `/etc/udev/rules.d/70-atk-a9.rules` and trigger `udevadm` for `hidraw`. If you prefer not to grant GUI elevation, install the rule manually using the commands above.

## License

[MIT](LICENSE) — © 2026 Acid-hastam
