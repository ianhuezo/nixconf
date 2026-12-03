#!/bin/sh
full=$(mktemp -p /tmp/theme-wizard)
trap 'rm -f "$full"' EXIT
aspect=${6:-0.2667}
curl -sfL --max-time 30 -A "Mozilla/5.0 (X11; Linux x86_64)" "$1" -o "$full" || curl -sfL --max-time 30 -A "theme-wizard/1.0" "$1" -o "$full" || exit 1
size=$(magick identify -format "%w %h" "$full[0]") || exit 1
crop=$(echo "$size" | awk -v cx="$2" -v cy="$3" -v z="$4" -v a="$aspect" '{
  W = $1; H = $2; h = H / z; w = h * a
  if (w > W) { w = W; h = w / a }
  x = cx * W - w / 2; y = cy * H - h / 2
  x = x < 0 ? 0 : (x > W - w ? W - w : x); y = y < 0 ? 0 : (y > H - h ? H - h : y)
  printf "%dx%d+%d+%d", w, h, x, y
}')
mkdir -p "$(dirname "$5")" && magick "$full[0]" -crop "$crop" +repage -resize "${7:-320x1200}" "$5"
