{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.quickshell;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  quickshellPath = /etc/nixos/dotfiles/quickshell;
  hasQuickshell = inputs ? quickshell && inputs.quickshell ? packages.${pkgs.stdenv.hostPlatform.system};
  mascot3d = pkgs.callPackage ../../../packages/mascot3d { };
  qsShaderSwap = pkgs.callPackage ../../../packages/qs-shader-swap { };
  quickshellUpstream = inputs.quickshell.packages.${pkgs.stdenv.hostPlatform.system}.default;
  quickshellUnwrapped = quickshellUpstream.unwrapped.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./quickshell-vulkan-device-pool.patch ];
  });
  quickshellPkg = quickshellUpstream.overrideAttrs {
    installPhase = ''
      mkdir -p $out
      cp -r ${quickshellUnwrapped}/* $out
    '';
  };
  quickshell = pkgs.symlinkJoin {
    name = "quickshell-with-mascot3d";
    paths = [ quickshellPkg ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for bin in $out/bin/*; do
        wrapProgram "$bin" --prefix NIXPKGS_QT6_QML_IMPORT_PATH : ${mascot3d}/${pkgs.qt6.qtbase.qtQmlPrefix} ${optionalString cfg.vulkan "--set QSG_RHI_BACKEND vulkan --set VK_INSTANCE_LAYERS VK_LAYER_QS_shader_swap"}
      done
    '';
  };
in
{
  options.modules.quickshell = {
    enable = mkEnableOption "Option to enable quickshell";
    vulkan = mkOption {
      type = types.bool;
      default = true;
      description = "Render quickshell with Vulkan, with the NVIDIA shader-swap layer, instead of OpenGL";
    };
  };

  config = mkIf (cfg.enable && isLinux && hasQuickshell) {
    home.packages = [
      quickshell
      pkgs.qt6.qtbase
      pkgs.qt6.qtdeclarative
      pkgs.qt6.qtsvg
      pkgs.qt6.qtimageformats
      pkgs.qt6.qtmultimedia
      pkgs.qt6.qt5compat
    ]
    ++ optional cfg.vulkan qsShaderSwap;

    home.file.".config/quickshell".source = config.lib.file.mkOutOfStoreSymlink quickshellPath;

    home.sessionVariables = {
      QS_CONFIG_PATH = "${config.home.homeDirectory}/.config/quickshell";
      QS_BASE_PATH = "${config.home.homeDirectory}/.config/quickshell";
      QML2_IMPORT_PATH = "${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix}:${quickshellPkg}/lib/qt-6/qml:${config.home.homeDirectory}/.config/quickshell";
      QML_IMPORT_PATH = "${config.home.homeDirectory}/.config/quickshell";
      QT_QML_ROOT_PATH = "${config.home.homeDirectory}/.config/quickshell";
    };
  };
}
