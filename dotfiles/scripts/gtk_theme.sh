#!/bin/sh
t=${1#file://}
slug=$(jq -r .slug "$t")
out=$(nix build --print-out-paths --out-link "$HOME/.cache/quickshell/gtk-theme" --impure --expr "let t = builtins.fromJSON (builtins.readFile $t); in (builtins.getFlake \"/etc/nixos\").lib.gtkThemeFromScheme { scheme = { inherit (t) slug; palette = builtins.mapAttrs (_: builtins.replaceStrings [ \"#\" ] [ \"\" ]) t.palette; }; }") || exit 1
name=$slug-$(basename "$out" | cut -c1-8)
mkdir -p "$HOME/.local/share/themes"
ln -sfn "$out/share/themes/$slug" "$HOME/.local/share/themes/$name"
dconf write /org/gnome/desktop/interface/gtk-theme "'$name'"
find "$HOME/.local/share/themes" -maxdepth 1 -type l ! -name "$name" -delete
