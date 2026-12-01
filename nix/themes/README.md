# Themes

Each folder holds one `theme.json`: plain data (slug, name, author, variant, wallpaper, palette, and optional per-theme fields like `workspaces`). The palette is base16 (`base00`-`base0F`) or base24 (adds `base10`-`base17`).

`active.nix` reads the active theme for nix. Quickshell rewrites that line when a theme is applied (`qs ipc call theme apply <folder>`), so the next rebuild matches what is on screen.
