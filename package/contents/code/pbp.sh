#!/bin/sh
# Helper for the Pixel Buds widget: runs pbpctrl for one device.
#
#   pbp.sh status  <pbpctrl> <address>
#   pbp.sh set-anc <pbpctrl> <address> <off|active|aware|adaptive>
#
# "status" prints the lines of "pbpctrl show battery" followed by "anc: <mode>".
# Anything else is "disconnected" or "error <message>".

PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
export PATH

cmd=$1
pbp=${2:-pbpctrl}
addr=$3

if ! command -v "$pbp" >/dev/null 2>&1; then
    echo "error pbpctrl not found"
    exit 0
fi
if [ -z "$addr" ]; then
    echo "error no device address"
    exit 0
fi

# The buds take one control connection at a time; this lock also covers
# several copies of the widget (tray plus panel).
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/pixelbuds-widget.lock"
if ! flock -w 20 9; then
    echo "error another command is still running"
    exit 0
fi

# pbpctrl connects the profile itself, so never call it unless BlueZ already
# has the buds connected. Otherwise it would wake buds sitting in the case.
if ! timeout 3 bluetoothctl info "$addr" 2>/dev/null | grep -q "Connected: yes"; then
    echo "disconnected"
    exit 0
fi

# Run pbpctrl with a time limit; on failure print "error <last line>".
run() {
    out=$(timeout 10 "$pbp" -d "$addr" "$@" 2>&1)
    rc=$?
    if [ $rc -ne 0 ]; then
        if [ $rc -eq 124 ]; then
            echo "error pbpctrl timed out"
        else
            msg=$(printf '%s\n' "$out" | tail -n 1)
            echo "error ${msg:-pbpctrl failed ($rc)}"
        fi
        return 1
    fi
    printf '%s\n' "$out"
}

case "$cmd" in
status)
    run show battery || exit 0
    anc=$(run get anc) && echo "anc: $anc"
    ;;
set-anc)
    # pbpctrl prints nothing on success; say so, since empty output means
    # the helper itself failed
    run set anc "$4" >/dev/null && echo "ok"
    ;;
*)
    echo "error unknown command"
    ;;
esac
