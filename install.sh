#!/bin/sh
# Install or update the widget for the current user.
set -e
cd "$(dirname "$0")"
if kpackagetool6 -t Plasma/Applet -s io.github.gamboozino.pixelbuds >/dev/null 2>&1; then
    kpackagetool6 -t Plasma/Applet -u package
else
    kpackagetool6 -t Plasma/Applet -i package
fi
echo "Done. Add \"Pixel Buds\" from the widget list, or enable it under System Tray Settings > Entries."
echo "After an update, restart Plasma to load the new version: systemctl --user restart plasma-plasmashell"
