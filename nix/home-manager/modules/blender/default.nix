{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.blender;
in
{
  options.modules.blender = {
    enable = mkEnableOption "Blender with the official Blender Lab MCP add-on and server";

    package = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../../packages/blender-mcp {
        blenderMcpServer = pkgs.callPackage ../../../packages/blender-mcp/server.nix { };
      };
      defaultText = literalExpression ''
        pkgs.callPackage ../../../packages/blender-mcp {
          blenderMcpServer = pkgs.callPackage ../../../packages/blender-mcp/server.nix { };
        }
      '';
      description = ''
        The Blender + MCP build. `bin/blender` enables the add-on on launch;
        `bin/blender-mcp` is the stdio MCP server for MCP clients.
      '';
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ cfg.package ];

    # Used by the server's `_for_cli` tools, which spawn background Blender.
    home.sessionVariables.BLENDER_PATH = "${cfg.package}/bin/blender-plain";
  };
}
