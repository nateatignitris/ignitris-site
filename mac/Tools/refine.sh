#!/bin/sh
# The refinement pass. Draws every screen six ways so each can be looked at and marked up before it ships:
# dark, light, the largest text size, a small window, a full-screen window, and with scroll bars always showing
# (what anyone with a mouse plugged in sees: a bar takes 15 points from whatever scrolls).
#
#   Tools/refine.sh [scene,scene…] [folder]
#
# With no scenes it draws them all. Pictures land in build/refine/{dark,light,big,small,wide,bars}/<scene>.png.
# Then, for every screen touched and its neighbours: look at the picture (not the code) for balance, alignment,
# spacing, hierarchy and consistency with the other screens; fix; draw again; repeat until nothing is left.
set -e
cd "$(dirname "$0")/.."
only="${1:+--only $1}"
out="${2:-build/refine}"
swift build 2>&1 | grep -E "error:|warning:" && { echo "Fix the build first."; exit 1; }
rm -rf "$out"
mkdir -p "$out"
app=.build/debug/Ignitris
# Scroll bars are set for each run, so the pictures don't change with whether a mouse happens to be plugged in.
quiet="-AppleShowScrollBars WhenScrolling"
$app --snapshot "$out/dark"  $only --width 1480 --height 948 $quiet >/dev/null 2>&1
$app --snapshot "$out/light" $only --width 1480 --height 948 --appearance light $quiet >/dev/null 2>&1
$app --snapshot "$out/big"   $only --width 1100 --height 760 --text 3 $quiet >/dev/null 2>&1
$app --snapshot "$out/small" $only --width 1100 --height 700 $quiet >/dev/null 2>&1
$app --snapshot "$out/wide"  $only --width 1920 --height 1080 $quiet >/dev/null 2>&1
$app --snapshot "$out/bars"  $only --width 1480 --height 948 -AppleShowScrollBars Always >/dev/null 2>&1
echo "Drawn into $out:"
ls "$out/dark" | tr '\n' ' '
echo
