#!/usr/bin/env python3
"""Rename raw screenshots to the canonical App Store names.

The order is the SCREENSHOTS.md shot list (capture order, which is NOT the
store order — arrange by persuasion at upload). Per platform the count differs
(the Nearby duel needs two devices), so pass the platform.

  # print the order to shoot in (do this first):
  Scripts/asc/organize-shots.py iphone --list

  # after dumping raw shots into <dir> (sorted by filename = capture order):
  Scripts/asc/organize-shots.py iphone <dir>
  Scripts/asc/organize-shots.py ipad   <dir>
  Scripts/asc/organize-shots.py mac    <dir>

Sorted by filename ascending — macOS names shots "Screenshot … at H.MM.SS",
Simulator names them by timestamp too, so lexical sort == capture order. Pass
--by-mtime if your names don't sort chronologically.

`make shots` captures straight to the canonical names and skips this entirely;
this is for shots taken freehand (⌘S, the Simulator's own capture, a device).
"""
import os
import sys

# Canonical shots in capture order (see SCREENSHOTS.md — the recommended STORE
# order differs; arrange at upload). Each: (name, needs_two_devices, what to
# capture). `needs_two_devices` marks shots the demo seed can't stage alone.
# Every shot is reachable in seconds from where the previous one left you —
# the demo stages the state, so these are navigation, never "play a game".
SHOTS = [
    ("mid-game", False,
     "Already on screen: the Free tab opens 34 moves in. Pinch/zoom so the "
     "board fills the frame with a little air around it, then capture. The "
     "shot that has to carry the whole listing."),
    ("choosing-a-line", False,
     "`make shots` stages it: the Free board with a dot pending, its candidate "
     "lines fanned out. By hand, tap any dot with a faint pinpoint and capture "
     "BEFORE committing. The one shot that explains the mechanic."),
    ("history", False,
     "`make shots` stages it; by hand, tap History. The chart and the recent-games list are already there — "
     "two rows read 'Daily'. Nothing else in the genre shows a curve like it."),
    ("replay", False,
     "`make shots` stages it; by hand, tap the top row in that list, then "
     "drag the scrubber to about halfway. "
     "Board plus openness chart: where did the position peak and die?"),
    ("daily", False,
     "`make shots` stages it; by hand, tap Daily. The day's fresh board, the "
     "streak and the countdown in the header — also the 'what you see on day "
     "one' shot."),
    ("new-game", False,
     "`make shots` stages it; by hand, the Free header's variant button (⌘N "
     "on Mac). Shows the "
     "variant row with its explanation line and Random Start."),
    ("mid-game-dark", False,
     "`make shots` stages it; by hand, Settings ▸ Appearance ▸ Dark, back to "
     "Free, re-frame as in shot 1, capture, then set Appearance back to "
     "System. Last because it's the one shot that changes a setting."),
    ("nearby", True,
     "The duel board with live standings. Needs a second device — do it last, "
     "or skip for v1."),
]


# Launch arguments that stage a shot without a tap (see DemoMode), for
# `make shots` to relaunch the demo with before capturing it.
STAGING = {
    "choosing-a-line": "-demo-pending",
    "history": "-demo-tab history",
    "replay": "-demo-screen replay",
    "daily": "-demo-tab daily",
    "new-game": "-demo-screen new-game",
    "mid-game-dark": "-demo-appearance dark",
}

# The iPhone Duo's set mixes its two screens: open (landscape) where the width
# shows — the board, the chart — folded (portrait) for the rest.
DUO_POSTURE = {
    "mid-game": "open",
    "choosing-a-line": "folded",
    "history": "open",
    "replay": "open",
    "daily": "folded",
    "new-game": "folded",
    "mid-game-dark": "folded",
    "nearby": "open",
}


def shots_for(platform, include_multi_device=False):
    return [(name, desc) for name, needs_two, desc in SHOTS
            if include_multi_device or not needs_two]


def rename_set(d, raw_files, names, platform, subdir=None):
    """Rename `raw_files` (already in capture order) to canonical names, into
    `d`/`subdir` when a subdir (a language) is given."""
    out = os.path.join(d, subdir) if subdir else d
    os.makedirs(out, exist_ok=True)
    for src, name in zip(raw_files, names):
        dst = f"{name}-{platform}.png"
        os.rename(os.path.join(d, src), os.path.join(out, dst))
        print(f"  {src}  →  {os.path.join(subdir, dst) if subdir else dst}")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = [a for a in sys.argv[1:] if a.startswith("--")]
    flagset = {f.split("=", 1)[0] for f in flags}
    langs = next(
        (f.split("=", 1)[1].split(",") for f in flags if f.startswith("--langs=")), None)
    if not args or args[0] not in ("iphone", "duo", "ipad", "mac"):
        sys.exit(
            "usage: organize-shots.py <iphone|duo|ipad|mac> "
            "[<dir> | --list] [--by-mtime] [--with-nearby] [--langs=en]")
    platform = args[0]
    shots = shots_for(platform, include_multi_device="--with-nearby" in flagset)
    names = [name for name, _ in shots]

    if "--plain" in flagset:  # machine-readable, for Scripts/shoot.sh
        for name, desc in shots:
            # "-" for none: `read` merges empty tab-separated fields.
            posture = DUO_POSTURE.get(name, "-") if platform == "duo" else "-"
            print(f"{name}\t{desc}\t{STAGING.get(name, '-')}\t{posture}")
        return

    if "--list" in flagset or len(args) < 2:
        print(f"Capture these {len(shots)} shots for {platform}, in this order:\n")
        for i, (name, desc) in enumerate(shots, 1):
            print(f"  {i}. {name}-{platform}.png")
            print(f"     {desc}")
        print("\nEverything is Light except the last shot (mid-game-dark), "
              "which flips\nSettings \u25b8 Appearance \u2014 no trip through "
              "the system settings needed.")
        print("\nThe Nearby duel needs a second device and is left out by "
              "default;\npass --with-nearby once you have two to hand.")
        print("\n`make shots PLATFORM=" + platform + "` captures straight to "
              "these names.\nFor freehand shots, drop them in a folder and:\n"
              f"  Scripts/asc/organize-shots.py {platform} <dir>")
        return

    d = args[1]
    raw = [f for f in os.listdir(d)
           if f.lower().endswith((".png", ".jpg", ".jpeg")) and not f.startswith(".")]
    key = (
        (lambda f: os.path.getmtime(os.path.join(d, f)))
        if "--by-mtime" in flagset else str.lower)
    raw.sort(key=key)

    # One flat set, or several equal-size language sets back-to-back.
    groups = langs or [None]
    expected = len(names) * len(groups)
    if len(raw) != expected:
        print(f"⚠ found {len(raw)} images but expected {expected} for {platform}"
              + (f" ({len(names)} shots × {len(groups)} languages)" if langs else "") + ".")
        print("  Files (sorted):", raw)
        sys.exit("Fix the folder (one image per shot, in capture order) and re-run.")

    for i, lang in enumerate(groups):
        chunk = raw[i * len(names):(i + 1) * len(names)]
        rename_set(d, chunk, names, platform, subdir=lang)
    print(f"\nRenamed {expected} shot(s) for {platform}"
          + (f" across {len(groups)} languages." if langs else "."))


if __name__ == "__main__":
    main()
