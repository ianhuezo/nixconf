#!/bin/sh
root=/tmp/theme-wizard/pixel
dir=$root/$(date +%s)
img=$(readlink -f "${1#file://}")
colors=$(echo "$2" | jq -c '.[0].palette | with_entries(select(.key < "base10"))')
icons=${3:-$(cd "$(dirname "$img")" && TERM=dumb timeout 120 claude -p --model opus --effort medium --tools Read --strict-mcp-config --add-dir "$(dirname "$img")" --output-format json \
  --system-prompt "You draw tiny pixel-art icons and answer with JSON only." \
  "Read $img. Draw 2 pixel-art workspace icons of something from this wallpaper (an object, symbol or chibi face), each exactly 15 strings of 15 characters. Each is {\"name\": \"...\", \"colors\": {\"a\": \"base09\", ...}, \"on\": [...], \"off\": [...]}: '.' is transparent and every other character maps to one of these theme palette keys: $colors. 'on' is the active workspace (bright, lit), 'off' an idle one (dim, unlit) with the same silhouette. Give each icon an \"animation\" played when its workspace is activated: a small effect suited to the object (a flame flickering, a book page closing, a bell ringing, a ball bouncing), {\"duration\": ms, \"loops\": 1 or -1 to repeat while active, \"origin\": pivot top|center|bottom|left|right, \"easing\": default, then any of these tracks as [[t from 0 to 1, value, optional easing], ...] keyframes starting and ending at rest: \"rotation\" degrees, \"x\"/\"y\" px on a 20px icon, \"scale\", \"scaleX\"/\"scaleY\" (squash, e.g. a page closing), \"opacity\"}; easings: linear, inQuad, outQuad, inOutQuad, inOutSine, outBack. Fill most of the canvas; bold, readable shapes with a 1-pixel darker outline and 4-6 colours including a highlight and a shadow tone. Return ONLY a JSON array of the 2 icons." </dev/null \
  | jq -r .result | awk '/^```/{f++; next} f==1 || !f' | tr -d '\n' | grep -o '\[.*\]')}
[ "${icons:-[]}" = "[]" ] || rm -rf "$root"
mkdir -p "$dir"
data=$(jq -cn --argjson variants "$2" --argjson icons "${icons:-[]}" '{variants: $variants, pixelIcons: $icons}')
count=$(echo "$data" | jq '.pixelIcons | length')
variants=$(echo "$data" | jq '.variants | length')
for i in $(seq 0 $((count - 1))); do
  for v in $(seq 0 $((variants - 1))); do
    for state in on off; do
      echo "$data" | jq -r --argjson i "$i" --argjson v "$v" --arg s "$state" '
        def byte: ascii_downcase | explode | map(if . >= 97 then . - 87 else . - 48 end) | .[0] * 16 + .[1];
        .variants[$v].palette as $p | .pixelIcons[$i] as $icon | $icon[$s] as $rows |
        "# ImageMagick pixel enumeration: \($rows | map(length) | max),\($rows | length),255,srgba",
        ($rows | to_entries[] | .key as $y | .value | split("") | to_entries[] |
          ($p[$icon.colors[.value] // ""] // "") as $hex |
          "\(.key),\($y): " + if $hex == "" then "(0,0,0,0)" else "(\($hex[1:3] | byte),\($hex[3:5] | byte),\($hex[5:7] | byte),255)" end)
      ' | magick txt:- -background none -gravity center -extent 30x30 "$dir/$i-$v-$state.png"
    done
  done
done
echo "$data" | jq -c --arg dir "$dir" --argjson vc "$variants" '[.pixelIcons | to_entries[] | .key as $i | .value + {files: [range(0; $vc) as $v | {on: "\($dir)/\($i)-\($v)-on.png", off: "\($dir)/\($i)-\($v)-off.png"}]}]'
