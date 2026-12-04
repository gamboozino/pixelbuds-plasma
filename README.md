# Pixel Buds for Plasma

A KDE Plasma 6 widget for Google Pixel Buds Pro and Pro 2. It shows battery for each bud and the case, and switches noise control between Off, Transparency, Noise cancelling and Adaptive.

It's a front end for [pbpctrl](https://github.com/qzed/pbpctrl), which does all the talking to the buds.

## Install

1. Install pbpctrl:

   ```sh
   cargo install pbpctrl --git https://github.com/qzed/pbpctrl/
   ```

   On Arch it's also in the AUR as `pbpctrl` or `pbpctrl-git`. The widget looks in `~/.local/bin` and `~/.cargo/bin` as well as your `PATH`. You can also set the full path in the widget settings.

2. Install the widget:

   ```sh
   ./install.sh
   ```

   This also turns on its system tray entry. Run it again after pulling changes; it updates the widget and turns the entry back on. You can also add it to a panel instead; it is listed as "Audio: Pixel Buds" so the tray sorts it between Audio Volume and Bluetooth.

## Use

- Left click opens the popup with battery levels and noise control.
- Middle click switches to the next noise control mode.
- The tray icon shows the current noise control mode (plain headphones until it is known).
- A small red dot appears on the icon when a bud drops to the low level (20% by default).
- The tray entry hides itself while the buds aren't connected, and comes back as soon as they connect.

The case only reports its battery while at least one bud is inside it. Otherwise the widget shows its last reading, dimmed; hover it to see how long ago it was taken.

The widget follows Bluetooth connections through BlueZ and only runs pbpctrl while the buds are connected, so it never wakes or reconnects them. It picks the first connected Pixel Buds Pro or Pro 2; with more than one pair, set the address in the widget settings.

## Settings

- pbpctrl command
- device address (empty picks the first connected Pixel Buds Pro or Pro 2)
- refresh interval for battery and noise control (default 60 seconds)
- low battery dot and its level
- whether Adaptive appears in the list

## License

GPL-3.0-or-later. pbpctrl is a separate project under MIT/Apache-2.0.

The noise control icons in `package/contents/icons` come from Google's [Material Symbols](https://github.com/google/material-design-icons) and are under the Apache License 2.0 (copy in the same folder). The Adaptive icon reuses the ear from `noise_control_on` with its own ring and sparkle.
