#!/bin/sh
backend=$1
img=$(readlink -f "${2#file://}")
prompt=$(cat "$(dirname "$0")/prompt.md")
loss=$(hyprctl monitors -j | jq --argjson s "[$(magick identify -format '%w,%h' "$img[0]")]" '[.[] | ($s[0] / $s[1]) / (.width / .height) | if . > 1 then 1 - 1 / . else 1 - . end] | max * 100 | round' 2>/dev/null)
[ "${loss:-0}" -gt 10 ] && prompt="$prompt

Filling the screen crops away $loss% of this wallpaper, so also add \`\"crop\": {\"cx\": 0.5, \"cy\": 0.4}\` to the object: the point the crop should centre on to keep the subject in view (for a character, their face) as fractions of the image's width and height from its top-left corner."
exec "$(dirname "$0")/ask_image.sh" "$backend" "$img" \
  "You design desktop colour themes from wallpapers and answer with JSON only." "$prompt"
