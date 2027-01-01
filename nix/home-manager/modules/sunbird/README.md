# Sunbird

Discord Phoenix (Discord's Rust desktop client) with Sunbird's loader,
`libphoenix.so`, preloaded through `LD_PRELOAD`.

`modules.sunbird.enable` installs `sunbird` (its desktop entry also handles
`discord://` links), centers the `com.discord.libdiscord` window in Hyprland, and
creates Sunbird's `themes/` folder. Quickshell's `services/Sunbird.qml` writes the
`Desktop` theme (`themes/desktop.theme.css`) from the palette whenever a theme
loads, the same way Kitty and Mako get their colors, so Super+T theme switches
reach Discord live. Sunbird polls the file's mtime. It must be a real file:
Sunbird rejects theme symlinks that leave its folder. Phoenix ignores
`XDG_DATA_HOME`. `themes.json` is only written when missing, so a theme picked
in Sunbird's settings stays picked. Themes only show while the **Desktop Themes**
plugin is on (installed from Sunbird's plugin catalog in Discord settings).
Without it, the log says `themes: no theme plugin is on`. Sunbird logs to stderr
only, so launch with `sunbird 2>log` to see it. Sunbird reads only the color variables
(`--bg-*`, `--text-*`, `--accent`, `--ui-border-color`). Component CSS and
`@import` from Vencord themes don't apply.

The wrapper passes `--secrets file`, so the login persists without a keyring: the
token is kept unencrypted in `~/.local/share/discord-phoenix/secrets.json` (0600).

| File | Purpose |
| --- | --- |
| `default.nix` | The home-manager module |
| `package.nix` | Discord Phoenix, the Sunbird loader and the `match` tool |
| `phoenix-ui.patch` | UI locators for Discord builds newer than Sunbird's pin |
| `phoenix-runtime.patch`, `native-access.patch` | Loader and runtime fixes on top of Sunbird |
| `match-ui.sh` | Body of `sunbird-match` |
| `update.sh` | Body of `sunbird-update` |
| `auto-update.sh` | Body of the `sunbird-update` timer |

## How it builds

- **Discord**: `full.distro` (a brotli tarball) from Discord's CDN, pinned in
  `pin`. It is unpacked, autopatchelf'd and wrapped as `bin/sunbird`.
- **Sunbird**: the repo pinned by `rev`/`hash`, with the three patches applied
  once. `phoenix-loader` (the `libphoenix.so` cdylib) and `sigscan` are built
  from that tree with nixpkgs' `rustPlatform`. Cargo deps come straight from
  its `Cargo.lock`.
- `SUNBIRD_VERSION` stands in for the git stamp that `crates/runtime/build.rs`
  would read. Without it, the loader reports version `0`, older than any site
  build.
- `RUSTC_BOOTSTRAP` + `-Zcrate-attr=feature(...)` turn on std APIs that
  upstream's newer stable rustc (via fenix) has but nixpkgs' doesn't yet
  (`map_or_default`, Rust 1.97). Drop them once nixpkgs' rustc stabilizes the
  feature. If a bump fails with `E0658 unstable library feature`, add that
  feature to the same flag.

## Updating

Discord Phoenix builds expire after about 14 days.

The `sunbird-update` user timer does step 1 daily. It builds the new version into
the `$XDG_STATE_HOME/nix/profiles/sunbird` profile, which `sunbird` launches, so
reopening Sunbird picks it up without a rebuild. The profile keeps two versions.
If a locator is lost or the build fails, it restores `pin`, keeps the current
version and sends a notification. Both it and a rebuild run `sunbird-prewarm`,
which scans a new Discord build ahead of time so its first launch skips the 14 s
locator scan (cached in `locators.json`). A rebuild sets the profile to `package.nix`'s
version.

```sh
systemctl --user start sunbird-update
journalctl --user -u sunbird-update
nix-env -p "$XDG_STATE_HOME/nix/profiles/sunbird" --rollback
```

1. **Discord**: run the updater, then rebuild.

   ```sh
   nix run /etc/nixos#nixosConfigurations.joyboy.config.home-manager.users.ianh.modules.sunbird.package.update
   ```

   It checks every Sunbird locator against the latest stable build and bumps
   `pin` only if none that work in the pinned build are lost. `Error: 5 locators
   missed this build` is normal: those 5 already miss in 2.0.101989.
2. **If it refuses**, set `pin.version` and `pin.sha256` by hand, then use
   `match` to fix `phoenix-ui.patch` for the new build:

   ```sh
   nix run /etc/nixos#nixosConfigurations.joyboy.config.home-manager.users.ianh.modules.sunbird.package.match
   ```

   It takes `--compare` and locator names (`'settings section'`, `'gif picker'`,
   ...). See `match-ui.sh` for the list.
3. **Sunbird** (optional): set `rev`, set `hash` to `lib.fakeHash` and copy the
   real one from the error, then set `commitDate` from the commit's UTC
   committer date:

   ```sh
   gh api repos/sunbird-tools/sunbird/commits/<rev> --jq .commit.committer.date
   ```

   Written as `YYYY.MM.DD.HHMM`. The patches must still apply.

## Upstream's build (reference)

Upstream builds everything through its flake
(`github:sunbird-tools/sunbird/prerelease`). The Linux loader is
`packages.x86_64-linux.site-local.passthru.parts.linux-x86_64`, defined in
`nix/release.nix`. `sigscan` is in `nix/packages.nix`.

- **crane**: a Nix library for building Cargo projects. It compiles a crate's
  dependencies in their own derivation (`buildDepsOnly`), so editing the crate
  doesn't recompile its dependency tree.
- **fenix**: Rust toolchains (stable, nightly, extra targets) as Nix packages.
  The Linux loader uses stable. Android needs nightly.
- **zig + cargo-zigbuild**: link the loader against glibc 2.35 (Ubuntu 22.04),
  so the released `.so` runs on any distro Discord's AppImage does.

None of that is needed here. The loader is only ever preloaded into a Phoenix
binary that is already patched against nixpkgs' glibc, and dependency caching
only pays off when the crate is rebuilt often. If upstream starts needing a
language feature newer than nixpkgs' rustc, and not just a std API, the fallback
is to build the loader from upstream's flake.
