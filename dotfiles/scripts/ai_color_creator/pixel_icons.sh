#!/bin/sh
dir=/tmp/theme-wizard/pixel
rm -rf "$dir" && mkdir -p "$dir"
icons=$(echo "$1" | jq '.pixelIcons // [] | length')
variants=$(echo "$1" | jq '.variants | length')
for i in $(seq 0 $((icons - 1))); do
  for v in $(seq 0 $((variants - 1))); do
    for state in on off; do
      echo "$1" | jq -r --argjson i "$i" --argjson v "$v" --arg s "$state" '
        def byte: ascii_downcase | explode | map(if . >= 97 then . - 87 else . - 48 end) | .[0] * 16 + .[1];
        .variants[$v].palette as $p | .pixelIcons[$i] as $icon | $icon[$s] as $rows |
        "# ImageMagick pixel enumeration: \($rows | map(length) | max),\($rows | length),255,srgba",
        ($rows | to_entries[] | .key as $y | .value | split("") | to_entries[] |
          ($p[$icon.colors[.value] // ""] // "") as $hex |
          "\(.key),\($y): " + if $hex == "" then "(0,0,0,0)" else "(\($hex[1:3] | byte),\($hex[3:5] | byte),\($hex[5:7] | byte),255)" end)
      ' | magick txt:- -scale 200% "$dir/$i-$v-$state.png"
    done
  done
done
echo "$1" | jq -c --arg dir "$dir" --argjson vc "$variants" '[.pixelIcons // [] | to_entries[] | .key as $i | {name: .value.name, files: [range(0; $vc) as $v | {on: "\($dir)/\($i)-\($v)-on.png", off: "\($dir)/\($i)-\($v)-off.png"}]}]'
