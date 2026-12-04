#!/bin/sh
# Install or update the widget for the current user and enable its tray entry.
set -e
cd "$(dirname "$0")"
id=io.github.gamboozino.pixelbuds

if kpackagetool6 -t Plasma/Applet -s "$id" >/dev/null 2>&1; then
    kpackagetool6 -t Plasma/Applet -u package
else
    kpackagetool6 -t Plasma/Applet -i package
fi

# Updating the package makes the system tray drop the entry, so (re)enable it
# in every system tray through Plasma's scripting interface.
qdbus=$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus || true)
if [ -n "$qdbus" ] && "$qdbus" org.kde.plasmashell >/dev/null 2>&1; then
    "$qdbus" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
const id = '$id';
let n = 0;
panels().forEach(p => p.widgets('org.kde.plasma.systemtray').forEach(w => {
    w.currentConfigGroup = ['General'];
    for (const key of ['extraItems', 'knownItems']) {
        let v = w.readConfig(key, []);
        if (typeof v === 'string') v = v ? v.split(',') : [];
        if (v.indexOf(id) < 0) v.push(id);
        w.writeConfig(key, v);
    }
    w.reloadConfig();
    n++;
}));
print(n ? 'Enabled in ' + n + ' system tray(s).' : 'No system tray found; add the widget to a panel instead.');
"
else
    echo "Plasma isn't running; enable \"Audio: Pixel Buds\" under System Tray Settings > Entries."
fi
