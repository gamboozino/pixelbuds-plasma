#!/bin/sh
# Helper for the Pixel Buds widget: runs pbpctrl for one device.
#
#   pbp.sh status  <pbpctrl> <address>
#   pbp.sh set-anc <pbpctrl> <address> <off|active|aware|adaptive>
#   pbp.sh settings <pbpctrl> <address>      -> "setting <name> true|false"
#                                               or "setting-error <name> <message>"
#   pbp.sh set-setting <pbpctrl> <address> <ohd|speech-detection|multipoint> <true|false>
#
# "status" prints battery lines from "pbpctrl show runtime", optional
# "place <bud>: in case|out of case", "anc: <mode>" or "anc-error <message>",
# and optional "codec: <NAME>".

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
# PipeWire / PulseAudio helper for active Bluetooth codec (bounded timeout).
print_codec() {
    command -v pactl >/dev/null 2>&1 || return 0
    tag=$(printf '%s' "$addr" | tr 'a-f:' 'A-F_')
    codec=$(timeout -k 1 2 env LC_ALL=C pactl list sinks 2>/dev/null | awk -v t="$tag" '
        BEGIN { tl = tolower(t); in_dev = 0 }
        /^[[:space:]]*Name:[[:space:]]*/ {
            in_dev = (index(tolower($0), "bluez_output." tl) > 0 || index(tolower($0), "bluez_sink." tl) > 0)
            next
        }
        in_dev && /(api\.bluez5\.codec|bluetooth\.codec)[[:space:]]*=/ {
            gsub(/.*=[[:space:]]*"?|"?[[:space:]]*$/, "")
            print tolower($0)
            exit
        }
    ')
    if [ -z "$codec" ]; then
        codec=$(timeout -k 1 2 env LC_ALL=C pactl list cards 2>/dev/null | awk -v t="$tag" '
            BEGIN { tl = tolower(t); in_dev = 0 }
            /^[[:space:]]*Name:[[:space:]]*/ {
                in_dev = (index(tolower($0), "bluez_card." tl) > 0)
                next
            }
            in_dev && /(api\.bluez5\.codec|bluetooth\.codec)[[:space:]]*=/ {
                gsub(/.*=[[:space:]]*"?|"?[[:space:]]*$/, "")
                print tolower($0)
                exit
            }
        ')
    fi
    if [ -n "$codec" ]; then
        case "$codec" in
            aac*) fmt="AAC" ;;
            sbc_xq*) fmt="SBC-XQ" ;;
            sbc*) fmt="SBC" ;;
            opus*) fmt="Opus" ;;
            lc3*) fmt="LC3" ;;
            ldac*) fmt="LDAC" ;;
            aptx_hd*) fmt="aptX HD" ;;
            aptx*) fmt="aptX" ;;
            msbc*) fmt="mSBC" ;;
            cvsd*) fmt="CVSD" ;;
            *) fmt=$(printf '%s' "$codec" | tr 'a-z' 'A-Z') ;;
        esac
        echo "codec: $fmt"
    fi
}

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
            off|active|aware|adaptive)
                if printf 'mode %s\n' "$5" > "$file.mode.tmp.$$" && mv -f "$file.mode.tmp.$$" "$file.mode"; then
                    echo "ok"
                else
                    rm -f "$file.mode.tmp.$$"
                fi
                ;;
        esac ;;
    case)
        case "$5" in ""|*[!0-9]*) exit 0 ;; esac
        case "$6" in ""|*[!0-9]*) exit 0 ;; esac
        if printf 'case %s %s\n' "$5" "$6" > "$file.case.tmp.$$" && mv -f "$file.case.tmp.$$" "$file.case"; then
            echo "ok"
        else
            rm -f "$file.case.tmp.$$"
        fi
        ;;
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
prefix="pixelbuds-widget-$(id -u)"
exec 9>"$runtime/$prefix.lock"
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
rm -f "$runtime/$prefix".??????
errfile=$(mktemp "$runtime/$prefix.XXXXXX") || { echo "error cannot create a temporary file"; exit 0; }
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
    # "show runtime" returns both battery and placement in one round-trip
    rt=$(run show runtime) || { printf '%s\n' "$rt"; exit 0; }
    printf '%s\n' "$rt" | awk '
        /^battery:/   { s = "b"; next }
        /^placement:/ { s = "p"; next }
        /^[^[:space:]]/ { s = "" }
        s == "b" && NF { sub(/^[[:space:]]+/, ""); print }
        s == "p" && NF { sub(/^[[:space:]]+/, ""); print "place " $0 }'
    if anc=$(run get anc); then
        echo "anc: $anc"
    else
        echo "anc-${anc}"    # "anc-error <message>"
    fi
    print_codec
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
    case "$4" in off|active|aware|adaptive) ;; *) echo "error unknown noise control mode"; exit 0 ;; esac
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
