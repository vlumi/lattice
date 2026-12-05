#!/usr/bin/env bash
# Guided App Store screenshot capture. Walks the shot list: launches the demo,
# tells you what to stage, and CAPTURES for you — no ⌘S, no renaming, no file
# shuffling. Output lands canonically named at
#   <OUT>/<platform>/<shot>-<platform>.png
# ready for the ASC upload (make asc-screenshots).
#   PLATFORM=iphone|duo|ipad|mac   (default iphone)
#   OUT=shots                  (default ./shots)
#   WITH_NEARBY=1              include the two-device Nearby shot
#   AUTO=1                     no prompts: every shot is staged by launch arguments
# Duo: each shot's posture (organize-shots.py's DUO_POSTURE) is set through
# DeviceHub's own buttons (Scripts/duo-posture.sh), or by hand when they can't be
# reached — simctl has no posture.
# Mac note: window capture needs Screen Recording permission for your terminal
# (System Settings ▸ Privacy) — macOS prompts on first use.
set -euo pipefail
cd "$(dirname "$0")/.."

PLATFORM="${PLATFORM:-iphone}"
OUT="${OUT:-shots}"
BUNDLE="fi.misaki.lattice"
APP_NAME="Lattice Five"
LIST_FLAGS=(--plain)
[ -n "${WITH_NEARBY:-}" ] && LIST_FLAGS+=(--with-nearby)

# The devices ASC wants, NOT demo.sh's small fast defaults: a 6.9" iPhone and a
# 13" iPad. Capturing on an SE or an Air yields images ASC refuses, which is
# only discovered at upload — so pin them here and check every shot below.
# Pro Max ONLY — the "Plus" is a 6.7" device and captures 1290x2796, which ASC
# refuses for the 6.9" class. Measured, not assumed.
# The set was shot on iOS 26 simulators: 27 adds the app's name to the iPad's
# status bar, so a shot from it wouldn't match the rest of the carousel.
export DEMO_RUNTIME="iOS-26"
case "$PLATFORM" in
    iphone) export DEVICE_PATTERN='iPhone 1[6-9] Pro Max'; EXPECT="1320x2868" ;;
    # iOS 27 only. Folded is portrait, open landscape: the way each is held.
    duo) export DEVICE_PATTERN='iPhone Duo' DEMO_RUNTIME=""; EXPECT="1398x2034|2853x2007" ;;
    ipad) export DEVICE_PATTERN='iPad Pro 13-inch'; EXPECT="2064x2752" ;;
    mac) EXPECT="2880x1800|1440x900" ;;
esac

png_size() {  # $1 = file → "WxH"
    python3 -c "
import struct, sys
d = open(sys.argv[1], 'rb').read(33)
w, h = struct.unpack('>II', d[16:24])
print(f'{w}x{h}')" "$1"
}

case "$PLATFORM" in
    mac) make build-mac >/dev/null ;;
    iphone | duo | ipad) make build-ios >/dev/null ;;
    *) echo "PLATFORM must be iphone | duo | ipad | mac" >&2; exit 2 ;;
esac

# One status bar for the whole carousel, whenever a shot is taken: the set's
# 13:27 on its day (a date sets the iPad's too), full battery, Wi-Fi only.
# simctl takes a date only as UTC with milliseconds, and shows it in this Mac's
# time zone — so convert from local.
pin_status_bar() {
    local shot_time
    shot_time=$(date -u -r "$(date -j -f "%Y-%m-%d %H:%M:%S" "2026-08-16 13:27:00" +%s)" \
        +%Y-%m-%dT%H:%M:%S.000Z)
    xcrun simctl status_bar "${SIM_UDID:-booted}" override --time "$shot_time" \
        --batteryState discharging --batteryLevel 100 --cellularMode notSupported \
        --wifiMode active --wifiBars 3
}

capture() {  # $1 = output file
    mkdir -p "$(dirname "$1")"
    if [ "$PLATFORM" = mac ]; then
        screencapture -o -x -l"$WINDOW_ID" "$1"
    elif [ "$PLATFORM" = duo ]; then
        capture_duo "$1"
    else
        # By UDID — `booted` grabs an arbitrary device with several sims open.
        # --display=internal silences the "No display specified" note.
        xcrun simctl io "${SIM_UDID:-booted}" screenshot --display=internal "$1" >/dev/null
    fi
}

# The Duo has two built-in screens and no default one: shoot both and keep the
# one in use — the other is plain black, a fraction of any real capture's bytes.
# Found by pixel size, so a listed external display is never shot.
capture_duo() {  # $1 = output file
    local tmp size screen shot best="" best_bytes=0 bytes
    tmp=$(mktemp -d)
    for size in "{1398, 2034}" "{2007, 2853}"; do
        screen=$(xcrun simctl io "$SIM_UDID" enumerate | awk -v size="$size" '
            /Screen ID:/ { id = $NF }
            index($0, "Pixel Size: " size) { print id; exit }')
        [ -n "$screen" ] || { echo "No $size screen on $SIM_UDID — is it an iPhone Duo?" >&2; exit 1; }
        shot="$tmp/$screen.png"
        xcrun simctl io "$SIM_UDID" screenshot --display="$screen" "$shot" >/dev/null 2>&1 || continue
        bytes=$(stat -f %z "$shot")
        if [ "$bytes" -gt "$best_bytes" ]; then best="$shot"; best_bytes="$bytes"; fi
    done
    [ -n "$best" ] || { echo "Neither Duo screen captured on $SIM_UDID." >&2; exit 1; }
    mv "$best" "$1"
    rm -rf "$tmp"
}

# Fold or unfold the Duo for a shot, by hand when DeviceHub's buttons can't be
# reached. Nothing when it's already there.
DUO_POSTURE_NOW=""
set_posture() {  # $1 = folded | open
    [ "$1" = "$DUO_POSTURE_NOW" ] && return 0
    local button=Closed
    [ "$1" = open ] && button=Open
    if ! Scripts/duo-posture.sh "$button" 2>/dev/null; then
        [ -z "${AUTO:-}" ] || { echo "Can't set the Duo $1 through DeviceHub." >&2; exit 1; }
        printf "  Set the Duo %s in DeviceHub (%s), then ⏎: " "$1" \
            "$([ "$1" = open ] && echo "unfolded, landscape" || echo "folded, portrait")"
        read -r _ </dev/tty
    fi
    DUO_POSTURE_NOW="$1"
    sleep 4  # the screens swap and the app re-lays out
}

# Find the app's window by PID, for a clean click-free `screencapture -l`.
mac_window_id() {
    for _ in $(seq 1 15); do
        local pid
        pid=$(pgrep -x "$APP_NAME" | head -1)
        if [ -n "$pid" ]; then
            if id=$(swift Scripts/asc/window-id.swift "$pid" 2>/dev/null); then
                echo "$id"; return 0
            fi
        fi
        sleep 1
    done
    return 1
}

# Quit and WAIT until the process is really gone — an open modal can stall the
# polite quit, and relaunching while the old instance lives makes `open` just
# activate it, silently keeping the previous run's launch args.
quit_app() {
    if [ "$PLATFORM" = mac ]; then
        pgrep -xq "$APP_NAME" || return 0
        osascript -e "tell application id \"$BUNDLE\" to quit" >/dev/null 2>&1 || true
        for _ in $(seq 1 8); do
            pgrep -xq "$APP_NAME" || return 0
            sleep 1
        done
        echo "  (app didn't quit politely — terminating it)"
        killall "$APP_NAME" >/dev/null 2>&1 || true
        sleep 1
        pgrep -xq "$APP_NAME" && { killall -9 "$APP_NAME" || true; sleep 1; }
    else
        xcrun simctl terminate "${SIM_UDID:-booted}" "$BUNDLE" >/dev/null 2>&1 || true
    fi
    return 0
}

# Relaunch the demo with a shot's staging arguments (see organize-shots.py's
# STAGING), so it needs no tap — the only way to stage a headless simulator.
relaunch() {  # $@ = extra launch arguments
    quit_app
    if [ "$PLATFORM" = mac ]; then
        open -n ".build-xcode/Build/Products/Debug/$APP_NAME.app" --args -demo-clean -demo-seed "$@"
        WINDOW_ID=$(mac_window_id) || { echo "App window never appeared." >&2; exit 1; }
    else
        xcrun simctl launch "$SIM_UDID" "$BUNDLE" -demo-clean -demo-seed "$@" >/dev/null
    fi
    # A relaunched demo draws its first frame after 2–4s on a 6.9" simulator.
    # A fixed wait, not "until the screen settles": the daily countdown never does.
    sleep 6
}

total=$(python3 Scripts/asc/organize-shots.py "$PLATFORM" "${LIST_FLAGS[@]}" | wc -l | tr -d ' ')

echo "━━━ $PLATFORM — launching demo ━━━"
quit_app  # a lingering instance would swallow the new launch args
udid_file=$(mktemp)
PLATFORM="$PLATFORM" LATTICE_UDID_FILE="$udid_file" Scripts/demo.sh >/dev/null
if [ "$PLATFORM" = mac ]; then
    WINDOW_ID=$(mac_window_id) || { echo "App window never appeared." >&2; exit 1; }
    sleep 1  # the app pins 1440x900 in demo mode; let that settle
else
    SIM_UDID=$(cat "$udid_file" 2>/dev/null || true)
    pin_status_bar
    sleep 3  # let the launch settle before the first stage prompt
fi
rm -f "$udid_file"

i=0
staged=0
while IFS=$'\t' read -r name desc staging posture; do
    [ "$staging" != - ] || staging=""
    [ "$posture" != - ] || posture=""
    i=$((i + 1))
    file="$OUT/$PLATFORM/${name}-${PLATFORM}.png"
    # A shot staged by hand starts from a plain demo, not the last staged one.
    if [ -z "$staging" ] && [ "$staged" = 1 ]; then
        relaunch
        staged=0
    fi
    echo ""
    echo "[$i/$total] $name${posture:+ ($posture)}"
    echo "  $desc"
    if [ -n "${AUTO:-}" ]; then
        [ -n "$staging" ] || [ "$i" = 1 ] || { echo "  no staging for $name — needs a hand" >&2; exit 1; }
    else
        printf "  ⏎ capture · s skip · q quit: "
        read -r reply </dev/tty
        [ "$reply" = q ] && { quit_app; exit 0; }
        [ "$reply" = s ] && continue
    fi
    [ -z "$posture" ] || set_posture "$posture"
    if [ -n "$staging" ] || [ -n "$posture" ]; then
        # shellcheck disable=SC2086  # the arguments are meant to split
        relaunch $staging
        staged=1
    fi
    while :; do
        capture "$file"
        size=$(png_size "$file")
        if echo "$size" | grep -qE "^($EXPECT)$"; then
            [ -z "${AUTO:-}" ] || { echo "  saved $file ($size)"; break; }
            printf "  saved %s (%s) — ⏎ next · r retake: " "$file" "$size"
        else
            # Loudly, and on the FIRST shot: ASC accepts a wrong-sized image and
            # then fails processing, so this would otherwise surface at upload
            # with the whole set to redo.
            printf "  ⚠ %s is %s, expected %s — the upload will refuse it.\n" \
                "$file" "$size" "$EXPECT"
            [ -z "${AUTO:-}" ] || exit 1
            printf "    ⏎ next anyway · r retake: "
        fi
        read -r again </dev/tty
        [ "$again" = r ] || break
    done
done < <(python3 Scripts/asc/organize-shots.py "$PLATFORM" "${LIST_FLAGS[@]}")

quit_app

echo ""
echo "Done. Set under $OUT/$PLATFORM/ — upload with: make asc-screenshots"
