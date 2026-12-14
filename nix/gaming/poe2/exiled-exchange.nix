{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_24,
  makeWrapper,
  makeDesktopItem,
  copyDesktopItems,
  jq,
  electron,
  wl-clipboard,
  libxtst,
  libxt,
}:
let
  version = "0.16.5";
  src = fetchFromGitHub {
    owner = "ianhuezo";
    repo = "Exiled-Exchange-2";
    rev = "c6ab9896b61f741ef8a36f63d8b781ca99735149";
    hash = "sha256-m9CTt39Wcf8R37f3dMMWgYzrrYNN0UgTno7hB3gGi3s=";
  };
  renderer = buildNpmPackage {
    pname = "exiled-exchange-2-renderer";
    inherit version src;
    sourceRoot = "${src.name}/renderer";
    nodejs = nodejs_24;
    npmDepsHash = "sha256-RB0c1rpp88Fgq1hR/gzoaD78eMqT+Cu3gY/Zq0O2UQg=";
    npmFlags = [ "--ignore-scripts" ];
    buildPhase = ''
      runHook preBuild
      npx vite build
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';
  };
in
buildNpmPackage {
  pname = "exiled-exchange-2";
  inherit version src;
  sourceRoot = "${src.name}/main";
  nodejs = nodejs_24;
  npmDepsHash = "sha256-zJf7eJQc9CuQ2t0dc3gxJ4kVCzna1ExQzphFIK5y8LY=";
  npmFlags = [ "--ignore-scripts" ];
  env.ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
  nativeBuildInputs = [
    makeWrapper
    copyDesktopItems
    jq
  ];

  buildPhase = ''
    runHook preBuild
    npx esbuild src/vision/link-worker.ts --bundle --platform=node --outfile=dist/vision.js
    npx esbuild src/main.ts --bundle --minify --platform=node \
      --external:electron --external:uiohook-napi --external:electron-overlay-window \
      --define:process.env.STATIC='"."' --define:process.env.VITE_DEV_SERVER_URL=null \
      --outfile=dist/main.js
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    app=$out/share/exiled-exchange-2
    mkdir -p $app/node_modules
    cp -r ${renderer}/. $app/
    cp dist/main.js dist/vision.js $app/
    jq '.main = "main.js"' package.json > $app/package.json
    cp -r node_modules/{uiohook-napi,electron-overlay-window,node-gyp-build,throttle-debounce} $app/node_modules/
    install -Dm644 build/icons/512x512.png $out/share/icons/hicolor/512x512/apps/exiled-exchange-2.png
    makeWrapper ${lib.getExe electron} $out/bin/exiled-exchange-2 \
      --add-flags $app \
      --prefix PATH : ${lib.makeBinPath [ wl-clipboard ]} \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          libxtst
          libxt
        ]
      }
    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "exiled-exchange-2";
      desktopName = "Exiled Exchange 2";
      exec = "exiled-exchange-2";
      icon = "exiled-exchange-2";
      categories = [ "Utility" ];
    })
  ];

  meta = {
    description = "Path of Exile trading app for price checking (Hyprland Wayland fork)";
    homepage = "https://github.com/ianhuezo/Exiled-Exchange-2";
    license = lib.licenses.mit;
    maintainers = [ "ianhuezo" ];
    platforms = lib.platforms.linux;
    mainProgram = "exiled-exchange-2";
  };
}
