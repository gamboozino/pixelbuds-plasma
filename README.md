# Pixel Buds Pro for Plasma

A KDE Plasma 6 widget for Google Pixel Buds Pro and Pro 2. It shows circular battery gauges with model illustrations for each bud and the case, live placement and Bluetooth audio codec status, switches noise control between Off, Transparency, Adaptive and ANC, and turns in-ear detection, conversation detection and multipoint on or off.

It's a front end for [pbpctrl](https://github.com/qzed/pbpctrl), which does all the talking to the buds.

<img src="docs/popup.png" width="470" alt="The popup in the system tray: connection status with placement and codec, circular battery rings for the left bud, right bud and case, the four noise control modes, and switches for in-ear detection, conversation detection and multipoint">

## Requirements

- KDE Plasma 6 with BlueZ (the `bluetoothctl` command; on Arch it's in `bluez-utils`)
- `flock` and `timeout` (util-linux and coreutils, installed almost everywhere)
- Optional: `pactl` (PipeWire/PulseAudio) to show the active Bluetooth audio codec (e.g. AAC, Opus, SBC)
- [pbpctrl](https://github.com/qzed/pbpctrl), which needs Rust to build. See its README for build dependencies (on Fedora, for example, `dbus-devel`, `protobuf-compiler` and `protobuf-devel`).

  ```sh
  cargo install pbpctrl --git https://github.com/qzed/pbpctrl/
  ```

  On Arch it's also in the AUR as `pbpctrl` or `pbpctrl-git`. The widget looks in `~/.local/bin` and `~/.cargo/bin` as well as your `PATH`, or you can set the full path in the widget settings.

## Install

Pick one:

- **From a release:** download `pixelbuds-plasma-<version>.plasmoid` from the [releases page](https://github.com/gamboozino/pixelbuds-plasma/releases). Then right-click the panel > Add Widgets > Get New Widgets > Install Widget From Local File, or run `kpackagetool6 -t Plasma/Applet -i pixelbuds-plasma-<version>.plasmoid`.
- **From source:** clone this repository and run `./install.sh`. Run it again after pulling changes to update. `./make-plasmoid.sh` builds the `.plasmoid` file.

The widget turns on its own system tray entry. If it doesn't appear, enable "Audio: Pixel Buds" under System Tray Settings > Entries. That name is what puts it between Audio Volume and Bluetooth in the tray. You can also add it to a panel on its own.

Updating the widget resets its settings (Plasma re-creates it), so set the device address or pbpctrl path again if you changed them. The last noise control mode and case reading are kept.

To uninstall:

```sh
kpackagetool6 -t Plasma/Applet -r io.github.gamboozino.pixelbuds
rm -r ~/.local/state/pixelbuds-widget
```

## Use

- Left click opens the popup with battery levels and noise control.
- Middle click switches to the next noise control mode.
- Switches in the popup turn in-ear detection, conversation detection and multipoint on or off. A switch is hidden if the buds don't report that setting.
- The tray icon shows the current noise control mode (plain headphones until it is known).
- A small red dot appears on the icon when a bud drops to the low level (20% by default).
- The tray entry hides itself while the buds aren't connected, and comes back as soon as they connect.

The case only reports its battery while at least one bud is inside it. Otherwise the widget shows its last reading, dimmed; hover it to see how long ago it was taken.

The widget follows Bluetooth connections through BlueZ and only runs pbpctrl while the buds are connected, so it never wakes or reconnects them. It picks the first connected Pixel Buds Pro or Pro 2; with more than one pair, set the address in the widget settings.

## Settings

- pbpctrl command
- device address (empty picks the first connected Pixel Buds Pro or Pro 2)
- refresh interval for battery and noise control (default 60 seconds)
- model icons (Automatic from device name, Pixel Buds Pro, Pixel Buds Pro 2 Porcelain, or Pixel Buds Pro 2 Hazel)
- low battery dot and its level
- whether Adaptive appears in the list

## Not affiliated with Google

Pixel Buds is a trademark of Google LLC. This is an independent project and is not made, endorsed or supported by Google.

## License

GPL-3.0-or-later. pbpctrl is a separate project under MIT/Apache-2.0.

The noise control and settings icons in `package/contents/icons` come from Google's [Material Symbols](https://github.com/google/material-design-icons) and are under the Apache License 2.0 (copy in the same folder). The Adaptive icon reuses the ear from `noise_control_on` with its own ring and sparkle. The earbud/case product illustrations (`bud-*.png`) and charging bolt icon are original assets created for this project under GPL-3.0-or-later.
