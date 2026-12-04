#!/bin/sh
# Helper for the Pixel Buds widget. Wraps pbpctrl and only talks to the buds
# when BlueZ says they are connected, so polling never wakes or pairs them.
#
#   pbp.sh status [pbpctrl] [address]
#   pbp.sh set-anc <pbpctrl> <address> <off|active|aware|adaptive>
#
# Output of "status" is line based:
#   device <address> <name...>
#   case: 80% (not charging)        <- straight from "pbpctrl show battery"
#   left bud: ...
#   right bud: ...
#   anc: active
# or "disconnected", or "error <message>".

PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
export PATH

cmd=$1
pbp=${2:-pbpctrl}
addr=$3

if ! command -v "$pbp" >/dev/null 2>&1; then
    echo "error pbpctrl not found"
    exit 0
fi

connected_buds() {
    # "Device AA:BB:CC:DD:EE:FF Name" for every connected device
    bluetoothctl devices Connected 2>/dev/null | while read -r _ a name; do
        if [ -n "$addr" ]; then
            [ "$a" = "$addr" ] && { echo "$a $name"; return; }
        else
            case "$name" in
                *"Pixel Buds"*) echo "$a $name"; return ;;
            esac
        fi
    done
}

case "$cmd" in
status)
    dev=$(connected_buds)
    if [ -z "$dev" ]; then
        echo "disconnected"
        exit 0
    fi
    a=${dev%% *}
    echo "device $dev"
    out=$("$pbp" -d "$a" show battery 2>&1) || { echo "error $(echo "$out" | tail -n1)"; exit 0; }
    echo "$out"
    anc=$("$pbp" -d "$a" get anc 2>&1) && echo "anc: $anc"
    ;;
set-anc)
    out=$("$pbp" -d "$addr" set anc "$4" 2>&1) || echo "error $(echo "$out" | tail -n1)"
    ;;
*)
    echo "error unknown command"
    ;;
esac
