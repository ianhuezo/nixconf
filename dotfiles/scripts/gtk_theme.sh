#!/bin/sh
t=${1#file://}
dir=${t%/theme.json}
slug=$(jq -r .slug "$t")
[ "$2" = build ] && exec nix build --out-link "$HOME/.cache/quickshell/gtk/${dir##*/}" "/etc/nixos#gtkThemes.${dir##*/}"
out=$(nix build --print-out-paths --out-link "$HOME/.cache/quickshell/gtk-theme" "/etc/nixos#gtkThemes.${dir##*/}") || exit 1
name=$slug-$(basename "$out" | cut -c1-8)
mkdir -p "$HOME/.local/share/themes"
ln -sfn "$out/share/themes/$slug" "$HOME/.local/share/themes/$name"
dconf write /org/gnome/desktop/interface/gtk-theme "'$name'"
find "$HOME/.local/share/themes" -maxdepth 1 -type l ! -name "$name" -delete
