{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.hyprlock;
in
{
  options.modules.hyprlock = {
    enable = mkEnableOption "Enable hyprlock config for hyprland";
    colorScheme = mkOption {
      type = types.attrs;
      default = null;
      description = "base16 color scheme input";
    };
  };
  config = mkIf cfg.enable {
    #why does home manager not just install the package normally... I can just configure it myself...  Maybe TODO: get rid of hm implementation
    programs.hyprlock = {
      enable = true;
      extraConfig = ''
              source = ${config.xdg.configHome}/hypr/hyprlock-theme.conf

              # BACKGROUND
              background {
                  monitor =
                  path = $wallpaper
                  blur_size = 0
                  blur_passes = 1
                  noise = 0.0117
                  contrast = 1.300
                  brightness = 0.600
                  vibrancy = 0.2100
                  vibrancy_darkness = 0.0
              }

              # GENERAL
              # NOTE: no_fade_in / grace / disable_loading_bar were removed from the
              # config in hyprlock >=0.9; they are now CLI flags (--no-fade-in, --grace).
              general {
                  hide_cursor = true
              }

              animations {
                  enabled = false
              }

              # INPUT FIELD
              input-field {
                  monitor =
                  size = 250, 50
                  outline_thickness = 3
                  dots_size = 0.26 # Scale of input-field height, 0.2 - 0.8
                  dots_spacing = 0.64 # Scale of dots' absolute size, 0.0 - 1.0
                  dots_center = true
                  outer_color = rgba(0, 0, 0, 0)
                  inner_color = $field
                  font_color = $text
                  fade_on_empty = true
                  placeholder_text = <i>Password...</i>
                  hide_input = false
                  position = 0, 80
                  halign = center
                  valign = bottom
              }

              # TIME
              label {
                  monitor =
                  text = cmd[update:1000] echo "<b><big> $(date +"%-H:%M:%S") </big></b>"
                  color = $text
                  font_size = 100
                  font_family = JetBrains Mono Nerd Font
                  position = 0, 90
                  halign = center
                  valign = center
              }
              # DATE
              label {
                monitor =
                text = cmd[update:18000000] echo "<b> $(date +"%A, %-d %B %Y") </b>"
                color = $text
                font_size = 36
                font_family = JetBrains Mono Nerd Font

                position = 0, -40
                halign = center
                valign = center
              }

              # USER
              label {
                  monitor =
                  text = Greetings, Ian 
                  color = $text
                  font_size = 24
                  font_family = JetBrains Mono Nerd Font Mono
                  position = 0, 30
        	        shadow_passes = 1
        	        shadow_boost = 1.2
        	        shadow_size = 3
        	        shadow_color = $shadow
                  halign = center
                  valign = bottom
              }
      '';
    };
    home.activation.hyprlockTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      [ -e ${config.xdg.configHome}/hypr/hyprlock-theme.conf ] || printf '%s\n' \
        '$wallpaper = ${config.home.homeDirectory}/Pictures/frieren.png' \
        '$text = rgba(${config.colorScheme.palette.base05}cc)' \
        '$field = rgba(${config.colorScheme.palette.base00}80)' \
        '$shadow = rgb(${config.colorScheme.palette.base00})' > ${config.xdg.configHome}/hypr/hyprlock-theme.conf
    '';

  };
}
