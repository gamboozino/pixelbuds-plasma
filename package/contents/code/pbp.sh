#!/bin/sh
# Helper for the Pixel Buds widget: runs pbpctrl for one device.
#
#   pbp.sh status  <pbpctrl> <address>
#   pbp.sh set-anc <pbpctrl> <address> <off|active|aware|adaptive>
#   pbp.sh set-eq <pbpctrl> <address> <low-bass> <bass> <mid> <treble> <upper-treble>
#   pbp.sh settings <pbpctrl> <address>      -> "setting <name> true|false", "eq <5 values>"
#                                               or "setting-error <name> <message>"
#   pbp.sh set-setting <pbpctrl> <address> <ohd|speech-detection|multipoint> <true|false>
#
# "status" prints the lines of "pbpctrl show battery", then "anc: <mode>" or
# "anc-error <message>". "set-anc" prints "ok". Anything else is
# "disconnected" or "error <message>".

PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
export PATH
# pbpctrl logs warnings (e.g. a busy connection it retries) to stderr; keep
# them, and their colour codes, out of the way
NO_COLOR=1
export NO_COLOR

cmd=$1
pbp=${2:-pbpctrl}
addr=$3

case "$pbp" in
    "~/"*) pbp="$HOME/${pbp#\~/}" ;;
esac

# Small per-device state (last mode, last case reading) kept outside the
# applet config so it survives updates of the widget.
#   pbp.sh state-get <pbpctrl> <address>               -> "mode X", "case LEVEL MS"
#   pbp.sh state-set <pbpctrl> <address> mode <mode>
#   pbp.sh state-set <pbpctrl> <address> case <level> <ms>
case "$cmd" in
state-get|state-set)
    hex='[0-9A-Fa-f][0-9A-Fa-f]'
    case "$addr" in
        $hex:$hex:$hex:$hex:$hex:$hex) ;;
        *) exit 0 ;;
    esac
    dir="${XDG_STATE_HOME:-$HOME/.local/state}/pixelbuds-widget"
    file="$dir/$(printf '%s' "$addr" | tr 'a-f:' 'A-F_')"
    if [ "$cmd" = state-get ]; then
        cat "$file.mode" "$file.case" 2>/dev/null
        exit 0
    fi
    mkdir -p "$dir" || exit 0
    case "$4" in
    mode)
        case "$5" in
            off|active|aware|adaptive) printf 'mode %s\n' "$5" > "$file.mode" ;;
        esac ;;
    case)
        case "$5" in ""|*[!0-9]*) exit 0 ;; esac
        case "$6" in ""|*[!0-9]*) exit 0 ;; esac
        printf 'case %s %s\n' "$5" "$6" > "$file.case" ;;
    esac
    exit 0
    ;;
esac

if ! command -v "$pbp" >/dev/null 2>&1; then
    echo "error pbpctrl not found"
    exit 0
fi
if [ -z "$addr" ]; then
    echo "error no device address"
    exit 0
fi
for tool in bluetoothctl flock timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        case "$tool" in
            bluetoothctl) echo "error bluetoothctl not found (part of BlueZ; bluez-utils on Arch)" ;;
            *) echo "error $tool not found (part of util-linux / coreutils)" ;;
        esac
        exit 0
    fi
done

# The buds take one control connection at a time; this lock also covers
# several copies of the widget (tray plus panel).
runtime=${XDG_RUNTIME_DIR:-/tmp}
exec 9>"$runtime/pixelbuds-widget.lock"
if ! flock -w 20 9; then
    echo "error another command is still running"
    exit 0
fi

# pbpctrl connects the profile itself, so never call it unless BlueZ already
# has the buds connected. Otherwise it would wake buds sitting in the case.
if ! timeout -k 1 3 bluetoothctl info "$addr" 2>/dev/null | grep -q "^[[:space:]]*Connected: yes$"; then
    echo "disconnected"
    exit 0
fi

# Only the lock holder creates these, so any left over are from a run that
# was killed before it could clean up.
rm -f "$runtime"/pixelbuds-widget.??????
errfile=$(mktemp "$runtime/pixelbuds-widget.XXXXXX") || { echo "error cannot create a temporary file"; exit 0; }
trap 'rm -f "$errfile"' EXIT
trap 'exit 1' TERM INT HUP   # so the EXIT trap also runs when the widget kills us

# Run pbpctrl with a time limit. Prints its stdout on success; on failure
# prints "error <message>" (the last line of its stderr) and returns 1.
run() {
    out=$(timeout -k 2 "${limit:-10}" "$pbp" -d "$addr" "$@" 2>"$errfile")
    rc=$?
    if [ $rc -eq 0 ]; then
        printf '%s\n' "$out"
        return 0
    fi
    if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then
        echo "error pbpctrl timed out"
    else
        msg=$(grep -v '^[[:space:]]*$' "$errfile" 2>/dev/null | tail -n 1)
        [ -n "$msg" ] || msg=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1)
        echo "error ${msg:-pbpctrl failed ($rc)}"
    fi
    return 1
}

case "$cmd" in
status)
    # "show runtime" has battery and placement in one read; print the battery
    # lines as they are and placement as "place <bud>: in case|out of case"
    rt=$(run show runtime) || { printf '%s\n' "$rt"; exit 0; }
    printf '%s\n' "$rt" | awk '
        /^battery:/   { s = "b"; next }
        /^placement:/ { s = "p"; next }
        /^[^ ]/       { s = "" }
        s == "b" && NF { sub(/^ +/, ""); print }
        s == "p" && NF { sub(/^ +/, ""); print "place " $0 }'
    if anc=$(run get anc); then
        echo "anc: $anc"
    else
        echo "anc-${anc}"    # "anc-error <message>"
    fi
    ;;
settings)
    # short limit: a setting the firmware doesn't answer shouldn't hold up
    # the queue for long
    limit=4
    for s in ohd speech-detection multipoint; do
        if v=$(run get "$s"); then
            echo "setting $s $v"
        else
            echo "setting-error $s ${v#error }"
        fi
    done
    # "[-3.50, 0.50, 1.00, -1.00, 2.50]" -> "eq -3.50 0.50 1.00 -1.00 2.50"
    if v=$(run get eq); then
        echo "eq $(printf '%s' "$v" | tr -d '[],')"
    else
        echo "setting-error eq ${v#error }"
    fi
    ;;
set-eq)
    # five bands, -6.0 .. 6.0 each
    shift 3
    [ $# -eq 5 ] || { echo "error need five values"; exit 0; }
    for v in "$@"; do
        case "$v" in
            ""|*[!0-9.-]*|*-*-*|?*-*) echo "error bad value"; exit 0 ;;
        esac
        awk -v v="$v" 'BEGIN { exit !(v + 0 >= -6 && v + 0 <= 6) }' || { echo "error value out of range"; exit 0; }
    done
    # "--" so negative values aren't taken for options
    if out=$(run set eq -- "$@"); then
        echo "ok"
    else
        printf '%s\n' "$out"
    fi
    ;;
set-setting)
    case "$4" in ohd|speech-detection|multipoint) ;; *) echo "error unknown setting"; exit 0 ;; esac
    case "$5" in true|false) ;; *) echo "error bad value"; exit 0 ;; esac
    if out=$(run set "$4" "$5"); then
        echo "ok"
    else
        printf '%s\n' "$out"
    fi
    ;;
set-anc)
    if out=$(run set anc "$4"); then
        echo "ok"
    else
        printf '%s\n' "$out"
    fi
    ;;
*)
    echo "error unknown command"
    ;;
esac
