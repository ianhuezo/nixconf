{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.sunbird;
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
    home.packages = [ cfg.package ];

    wayland.windowManager.hyprland.settings.windowrule = [
      "match:class ^(com\\.discord\\.libdiscord)$, center on"
    ];
  };
}
