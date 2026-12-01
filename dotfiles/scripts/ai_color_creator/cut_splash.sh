#!/bin/sh
full=/tmp/theme-wizard/full
curl -sL --max-time 30 -A "Mozilla/5.0 (X11; Linux x86_64)" "$1" -o "$full" || exit 1
size=$(magick identify -format "%w %h" "$full[0]") || exit 1
crop=$(echo "$size" | awk -v cx="$2" -v cy="$3" -v z="$4" '{
  W = $1; H = $2; h = H / z; w = h * 0.2667
  if (w > W) { w = W; h = w / 0.2667 }
  x = cx * W - w / 2; y = cy * H - h / 2
  x = x < 0 ? 0 : (x > W - w ? W - w : x); y = y < 0 ? 0 : (y > H - h ? H - h : y)
  printf "%dx%d+%d+%d", w, h, x, y
}')
mkdir -p "$(dirname "$5")" && magick "$full[0]" -crop "$crop" +repage -resize 320x1200 "$5"
