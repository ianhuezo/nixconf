#!/bin/sh
[ -n "$4" ] || { echo "$1"; exit; }
t=$HOME/.cache/quickshell/wallpapers/$(printf %s "$*" | md5sum | cut -c1-16).png
[ "$t" -nt "$1" ] || {
  mkdir -p "${t%/*}"
  crop=$(magick identify -format "%w %h" "$1[0]" | awk -v a="$2" -v cx="$3" -v cy="$4" '{
    W = $1; H = $2; w = W; h = W / a
    if (h > H) { h = H; w = H * a }
    x = cx * W - w / 2; y = cy * H - h / 2
    x = x < 0 ? 0 : (x > W - w ? W - w : x); y = y < 0 ? 0 : (y > H - h ? H - h : y)
    printf "%dx%d+%d+%d", w, h, x, y
  }')
  magick "$1[0]" -crop "$crop" +repage -define png:compression-level=1 "$t.$$.png" && mv -f "$t.$$.png" "$t" || { rm -f "$t.$$.png"; echo "$1"; exit; }
}
echo "$t"
