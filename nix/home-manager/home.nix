{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
let
  nix-colors = import inputs.nix-colors { };
  cavaPath = /etc/nixos/dotfiles/cava;
  quickshellConfPath = /etc/nixos/dotfiles/quickshell_conf;
  scriptsPath = /etc/nixos/dotfiles/scripts;
  vesktopThemePath = /etc/nixos/dotfiles/vesktop/themes;
  ompConfigPath = /etc/nixos/dotfiles/omp/config.yml;
  ompModelsPath = /etc/nixos/dotfiles/omp/models.yml;
  ompRulesPath = /etc/nixos/dotfiles/omp/rules;
  fullScheme = import ../themes/active.nix;
in
{

  imports = [
    nix-colors.homeManagerModules.default
    ./modules/programs/neovim
    ./modules/programs/kitty
    ./modules/programs/mako
    ./modules/shells/zsh
    ./modules/xdg
    ./modules/quickshell
    ./modules/window-managers/hyprland
    ./modules/programs/rust
    ./modules/programs/git
    ./modules/voice-clone
    ./modules/ollama
    ./modules/stocks
    ./modules/sunbird
    ./modules/blender
  ];

  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = "ianh";
  home.homeDirectory = "/home/ianh";
  #TODO for later I'll need to add this theme to places
  colorScheme = builtins.intersectAttrs { slug = 0; name = 0; author = 0; variant = 0; palette = 0; } fullScheme;
  # theme = fullScheme.theme;

  modules.neovim = {
    enable = true;
    colorScheme = config.colorScheme;
  };

  modules.kitty = {
    enable = true;
    colorScheme = config.colorScheme;
  };

  modules.mako = {
    enable = true;
    colorScheme = config.colorScheme;
  };

  modules.zsh = {
    enable = true;
  };

  modules.xdg = {
    enable = true;
  };

  modules.quickshell = {
    enable = true;
  };
  modules.hyprland = {
    enable = true;
    colorScheme = config.colorScheme;
  };

  modules.rust = {
    enable = true;
  };

  modules.git = {
    enable = true;
  };

  modules.voice-clone = {
    enable = true;
  };

  modules.ollama = {
    enable = true;
    models = [ "qwen3.8:27b" ];
  };

  modules.stocks = {
    enable = true;
  };

  modules.sunbird = {
    enable = true;
  };

  modules.blender = {
    enable = true;
  };

  programs.vesktop = {
    enable = true;
    settings = {
      enabledThemes = [
        "${toString vesktopThemePath}/system24.theme.css"
      ];

      splashTheming = true;
      splashColor = "#${config.colorScheme.palette.base05}";
      splashBackground = "#${config.colorScheme.palette.base00}";
      customTitleBar = true;
      tray = false;
      minimizeToTray = false;
    };
  };
  home.file."${config.xdg.configHome}/vesktop/settings.json".force = true;

  home.activation.syncplayPlayerPath = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cfg="${config.xdg.configHome}/syncplay.ini"
    if [ -f "$cfg" ] && grep -q '^playerpath' "$cfg"; then
      run ${pkgs.gnused}/bin/sed -i 's|^playerpath = .*|playerpath = ${pkgs.vlc}/bin/vlc|' "$cfg"
    elif [ ! -e "$cfg" ]; then
      run install -m644 ${pkgs.writeText "syncplay.ini" ''
        [client_settings]
        playerpath = ${pkgs.vlc}/bin/vlc
      ''} "$cfg"
    fi
  '';

  # This value determines the Home Manager release that your config.home.ration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "24.05"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  home.packages = with pkgs; [
    vlc
    qbittorrent
    imagemagick
    bash
    spotify
    gh
    tea
    typescript
    typescript-language-server
    syncplay
    claude-code
    inputs.hyprland-qtutils.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  home.file.".config/custom_scripts".source = config.lib.file.mkOutOfStoreSymlink scriptsPath;
  home.file.".config/cava_conf".source = config.lib.file.mkOutOfStoreSymlink cavaPath;
  home.file.".config/quickshell_conf".source = config.lib.file.mkOutOfStoreSymlink quickshellConfPath;
  home.file.".config/vesktop/themes".source = config.lib.file.mkOutOfStoreSymlink vesktopThemePath;
  home.file.".omp/agent/config.yml" = {
    source = config.lib.file.mkOutOfStoreSymlink ompConfigPath;
    force = true;
  };
  home.file.".omp/agent/models.yml" = {
    source = config.lib.file.mkOutOfStoreSymlink ompModelsPath;
    force = true;
  };
  home.file.".omp/agent/rules" = {
    source = config.lib.file.mkOutOfStoreSymlink ompRulesPath;
    force = true;
  };
  home.file."${config.home.homeDirectory}/Pictures" = {
    source = ../../wallpapers;
    recursive = true;
  };

  home.sessionVariables = {
    QT_QPA_PLATFORM = "wayland";
    STEAM_EXTRA_COMPAT_TOOLS_PATHS = "\${HOME}/.steam/root/compatibilitytools.d";
    NIXOS_OZONE_WL = "1";
    STEAMVR_LH_ENABLE = "true";
  };

  programs.home-manager.enable = true;
}
