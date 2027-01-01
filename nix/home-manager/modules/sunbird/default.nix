{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.sunbird;
  sunbirdHome = "${config.home.homeDirectory}/.local/share/discord-phoenix/sunbird";
  themesJson = pkgs.writeText "themes.json" (builtins.toJSON { active = "desktop.theme.css"; });
  profile = "${config.xdg.stateHome}/nix/profiles/sunbird";
  launcher = pkgs.writeShellScriptBin "sunbird" ''
    exec "${profile}/bin/sunbird" "$@"
  '';
  prewarm = pkgs.writeShellApplication {
    name = "sunbird-prewarm";
    runtimeInputs = with pkgs; [
      coreutils
      diffutils
    ];
    text = ''
      state=${sunbirdHome}
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      new=$tmp/.local/share/discord-phoenix/sunbird
      mkdir -p "$new" "$state"
      cp "$state/locators.json" "$new/" 2>/dev/null || true
      env -i HOME="$tmp" PATH="$PATH" timeout 60 "$1/bin/sunbird" > /dev/null 2>&1 || true
      if [[ -s $new/locators.json ]] && ! cmp -s "$new/locators.json" "$state/locators.json"; then
        cp "$new/locators.json" "$state/locators.json.new"
        mv "$state/locators.json.new" "$state/locators.json"
      fi
    '';
  };
  autoUpdate = pkgs.writeShellApplication {
    name = "sunbird-auto-update";
    runtimeInputs = with pkgs; [
      coreutils
      diffutils
      git
      gnugrep
      libnotify
      nix
      prewarm
    ];
    text = ''
      profile=${profile}
      ${builtins.readFile ./auto-update.sh}
    '';
  };
in
{
  options.modules.sunbird = {
    enable = mkEnableOption "Discord Phoenix with the Sunbird client mod";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = literalExpression "pkgs.callPackage ./package.nix { }";
      description = ''
        The Sunbird build. Its `match` passthru checks the UI patch locators
        against Sunbird's supported Discord build and the pinned one.
      '';
    };
  };

  config = mkIf cfg.enable {
    home.packages = [
      cfg.package
      (hiPrio launcher)
    ];

    wayland.windowManager.hyprland.settings.windowrule = [
      "match:class ^(com\\.discord\\.libdiscord)$, center on"
    ];

    home.activation.sunbirdTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p "${sunbirdHome}/themes"
      if [ ! -e "${sunbirdHome}/themes.json" ]; then
        run install -m644 ${themesJson} "${sunbirdHome}/themes.json"
      fi
    '';

    home.activation.sunbirdProfile = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.nix}/bin/nix-env -p "${profile}" --set ${cfg.package}
      run ${getExe prewarm} ${cfg.package}
    '';

    systemd.user.services.sunbird-update = {
      Unit.Description = "Update Discord Phoenix for Sunbird";
      Service = {
        Type = "oneshot";
        ExecStart = getExe autoUpdate;
        Nice = 19;
      };
    };
    systemd.user.timers.sunbird-update = {
      Unit.Description = "Update Discord Phoenix for Sunbird daily";
      Timer = {
        OnCalendar = "daily";
        Persistent = true;
        RandomizedDelaySec = "10m";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
