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

Other compatible COMPX `0xFF02` receivers/mice under those vendor IDs are detected for basic read-only status (model/battery), while persistent configuration writes are enabled only for recognized `(CID, MID)` identities above and bound strictly to the selected `/dev/hidraw*` node, kernel device `instance_id` (sysfs HID instance path, USB bus/devnum, physical port, and devtmpfs node metadata), VID/PID, CID/MID, and protocol layout.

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

If Linux denies access to `/dev/hidraw*`, you can either:

1. Click **Grant device access** inside the panel (runs a single `pkexec` step that writes only the fixed, reviewed rule below — never reading a file from the plugin checkout — refuses to overwrite a differing pre-existing `/etc/udev/rules.d/70-atk-a9.rules`, and reloads only the matching `hidraw` control endpoints), **or**
2. Install the rule manually (preserving any existing file at that path):

```bash
test ! -e /etc/udev/rules.d/70-atk-a9.rules && sudo install -m 0644 udev/70-atk-a9.rules /etc/udev/rules.d/70-atk-a9.rules
sudo udevadm control --reload-rules
# Trigger only the matching control hidraw node(s) (or unplug and replug the receiver):
for h in /sys/class/hidraw/hidraw*; do
  iface=$(readlink -f "$h/device")
  while [ "$iface" != "/" ] && [ ! -f "$iface/bInterfaceNumber" ]; do iface=$(dirname "$iface"); done
  [ -f "$iface/bInterfaceNumber" ] && [ "$(cat "$iface/bInterfaceNumber")" = "01" ] || continue
  dev=$(dirname "$iface")
  [ "$(cat "$dev/idVendor" 2>/dev/null)" = "373b" ] || continue
  case "$(cat "$dev/idProduct" 2>/dev/null)" in
    10c9|1216|1085|11a9|11d9|11f4) sudo udevadm trigger --subsystem-match=hidraw --sysname-match="$(basename "$h")" ;;
  esac
done
```

The rule restricts access strictly to vendor `373b`, known receiver product IDs (`10c9`, `1216`, `1085`, `11a9`, `11d9`, `11f4`), and vendor control interface `01` — leaving keyboard/mouse input interfaces (`00`/`02`) and unrelated USB devices untouched:

```udev
# ATK Dragonfly A9 / compatible NearLink receivers — control interface (01) only
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="10c9", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="1216", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="1085", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="11a9", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="11d9", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
SUBSYSTEM=="hidraw", ENV{ID_VENDOR_ID}=="373b", ENV{ID_MODEL_ID}=="11f4", ENV{ID_USB_INTERFACE_NUM}=="01", TAG+="uaccess", MODE="0660"
```

## Removal

```bash
omarchy plugin remove io.github.acid-hastam.atk-a9
```

To also remove the optional `udev` rule if you installed it:

```bash
sudo rm -f /etc/udev/rules.d/70-atk-a9.rules
sudo udevadm control --reload-rules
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

Clicking **Grant device access** uses `pkexec` solely to write the fixed, inline `udev` rule content (scoped to vendor `373b`, the six listed receiver product IDs, and control interface `01`) into `/etc/udev/rules.d/70-atk-a9.rules` if no differing file already exists there, reload rules, and trigger only matching `hidraw` nodes. It never reads or executes files from the plugin checkout. If you prefer not to grant GUI elevation, install the rule manually using the commands above.

## License

[MIT](LICENSE) — © 2026 Acid-hastam
