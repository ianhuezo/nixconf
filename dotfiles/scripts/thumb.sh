#!/bin/sh
t=$HOME/.cache/quickshell/theme-thumbs/$(printf %s "$1" | md5sum | cut -c1-16).jpg
mkdir -p "${t%/*}"
[ "$t" -nt "$1" ] || { magick "$1[0]" -resize 640x360^ -gravity center -extent 640x360 -quality 92 "$t.$$.jpg" && mv -f "$t.$$.jpg" "$t"; }
echo "$t"
