# Sunbird

Discord Phoenix (Discord's Rust desktop client) with Sunbird's loader,
`libphoenix.so`, preloaded through `LD_PRELOAD`.

`modules.sunbird.enable` installs `sunbird` (its desktop entry also handles
`discord://` links) and centers the `com.discord.libdiscord` window in Hyprland.

| File | Purpose |
| --- | --- |
| `default.nix` | The home-manager module |
| `package.nix` | Discord Phoenix, the Sunbird loader and the `match` tool |
| `phoenix-ui.patch` | UI locators for Discord builds newer than Sunbird's pin |
| `phoenix-runtime.patch`, `native-access.patch` | Loader and runtime fixes on top of Sunbird |
| `match-ui.sh` | Body of `sunbird-match` |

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

1. **Discord**: set `pin.version`, then `pin.sha256` from
   `nix-prefetch-url <url>`.
2. **Check the UI locators** against the new build:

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
