{
  lib,
  stdenv,
  fetchFromGitHub,
  applyPatches,
  rustPlatform,
  llvmPackages,
  fetchurl,
  runCommand,
  writeShellApplication,
  coreutils,
  gnugrep,
  gnused,
  gnutar,
  jq,
  brotli,
  autoPatchelfHook,
  addDriverRunpath,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  alsa-lib,
  at-spi2-core,
  cairo,
  cups,
  curl,
  dbus,
  fontconfig,
  freetype,
  glib,
  libGL,
  libdrm,
  libgbm,
  libpulseaudio,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  nspr,
  nss,
  openssl,
  pango,
  pipewire,
  vulkan-loader,
  wayland,
  zlib,
}:
let
  rev = "953dd5671f8ffc806313a00a19251ca24674070f";
  commitDate = "2026.12.19.2201";
  sunbird = applyPatches {
    src = fetchFromGitHub {
      owner = "sunbird-tools";
      repo = "sunbird";
      inherit rev;
      hash = "sha256-2YnzPlvzEDBe/YuZpiyOcAMH2hkNKyHcCLrwEKvQ8Ik=";
    };
    patches = [
      ./phoenix-ui.patch
      ./phoenix-runtime.patch
      ./native-access.patch
    ];
  };
  sunbirdVersion = (lib.importTOML "${sunbird}/Cargo.toml").workspace.package.version;
  cargoDeps = rustPlatform.importCargoLock {
    lockFile = "${sunbird}/Cargo.lock";
    allowBuiltinFetchGit = true;
  };
  crate =
    pname:
    rustPlatform.buildRustPackage {
      inherit pname cargoDeps;
      version = sunbirdVersion;
      src = sunbird;
      nativeBuildInputs = [ llvmPackages.clang ];
      cargoBuildFlags = [
        "-p"
        pname
      ];
      doCheck = false;
      env = {
        SUNBIRD_VERSION = "${commitDate}-${builtins.substring 0 9 rev}";
        RUSTC_BOOTSTRAP = 1;
        RUSTFLAGS = "-Zcrate-attr=feature(result_option_map_or_default)";
      };
    };
  loader = crate "phoenix-loader";
  sigscan = crate "sigscan";
  supported = (lib.importJSON "${sunbird}/web/discord.json").distros.linux-x86_64;
  pin = rec {
    version = "2.0.102204";
    url = "https://stable.dl2.discordapp.net/distro/phoenix/stable/linux/x64/${version}/full.distro";
    sha256 = "5c07dec9a82f8b5510b1d90e95fb71ce053b2c0067a0a7b23f3b4768f601a46b";
  };
  distro =
    build:
    fetchurl {
      name = "discord-phoenix-${build.version}.distro";
      inherit (build) url sha256;
    };
  executable =
    build:
    runCommand "discord-phoenix-${build.version}" { nativeBuildInputs = [ brotli ]; } ''
      brotli -dc ${distro build} | tar -xO files/bin/discord-phoenix > "$out"
    '';
in
stdenv.mkDerivation {
  pname = "sunbird";
  version = "${sunbirdVersion}-discord-${pin.version}";

  src = distro pin;

  nativeBuildInputs = [
    brotli
    autoPatchelfHook
    makeWrapper
    copyDesktopItems
  ];

  buildInputs = [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    fontconfig
    freetype
    glib
    libdrm
    libgbm
    libpulseaudio
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    openssl
    pango
    stdenv.cc.cc.lib
    wayland
    zlib
  ];

  runtimeDependencies = [
    libGL
    libxkbcommon
    pipewire
    vulkan-loader
    wayland
  ];

  unpackPhase = ''
    runHook preUnpack
    mkdir source
    brotli -dc "$src" | tar -x -C source --strip-components=1 files
    cd source
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/opt
    cp -r . $out/opt/discord-phoenix
    patchelf --add-needed libstdc++.so.6 $out/opt/discord-phoenix/lib/discord-phoenix/discord-openh264-helper
    install -Dm644 ${sunbird}/crates/ui-desktop/src/tools.sunbird.Sunbird.png \
      $out/share/icons/hicolor/64x64/apps/tools.sunbird.Sunbird.png
    makeWrapper $out/opt/discord-phoenix/bin/discord-phoenix $out/bin/sunbird \
      --add-flags "--secrets file" \
      --prefix LD_PRELOAD : ${loader}/lib/libphoenix.so \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          curl
          fontconfig
        ]
      }:${addDriverRunpath.driverLink}/lib
    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "sunbird";
      desktopName = "Sunbird";
      comment = "Discord Phoenix with Sunbird";
      exec = "sunbird %U";
      icon = "tools.sunbird.Sunbird";
      mimeTypes = [ "x-scheme-handler/discord" ];
      startupWMClass = "com.discord.libdiscord";
      categories = [
        "Network"
        "InstantMessaging"
      ];
    })
  ];

  passthru.match = writeShellApplication {
    name = "sunbird-match";
    runtimeInputs = [
      coreutils
      gnugrep
      sigscan
    ];
    text = ''
      old=${executable supported}
      new=${executable pin}
      ${builtins.readFile ./match-ui.sh}
    '';
  };

  passthru.update = writeShellApplication {
    name = "sunbird-update";
    runtimeInputs = [
      brotli
      coreutils
      curl
      gnugrep
      gnused
      gnutar
      jq
      sigscan
    ];
    text = ''
      old=${executable pin}
      old_version=${pin.version}
      old_sha256=${pin.sha256}
      ${builtins.readFile ./update.sh}
    '';
  };

  meta = {
    description = "Discord Phoenix with the Sunbird client mod preloaded";
    homepage = "https://sunbird.tools";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "sunbird";
  };
}
