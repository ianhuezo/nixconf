{
  description = "My Home Manager Configuration";
  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixd.url = "github:nix-community/nixd";
    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland = {
      # v0.54.3
      url = "git+https://github.com/hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland-plugins = {
      url = "github:hyprwm/hyprland-plugins";
      inputs.hyprland.follows = "hyprland";
    };
    Hyprspace = {
      url = "github:KZDKM/Hyprspace";
      # Hyprspace uses latest Hyprland. We declare this to keep them in sync.
      inputs.hyprland.follows = "hyprland";
    };
    nix-colors.url = "github:misterio77/nix-colors";
    swww.url = "github:LGFae/swww/v0.11.2";
    quickshell = {
      url = "git+https://git.outfoxxed.me/outfoxxed/quickshell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprland-qtutils = {
      url = "github:hyprwm/hyprland-qtutils";
    };
    hexecute = {
      url = "github:ThatOtherAndrew/Hexecute";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      ...
    }@inputs:
    let
      lib = nixpkgs.lib;
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [
          (final: prev: {
            sass = final.dart-sass;
            nodePackages = {
              sass = final.dart-sass;
            };
          })
        ];
      };
      inherit (inputs.nix-colors.lib-contrib { inherit pkgs; }) gtkThemeFromScheme;
      blenderMcp = pkgs.callPackage ./nix/packages/blender-mcp {
        blenderMcpServer = pkgs.callPackage ./nix/packages/blender-mcp/server.nix { };
      };
    in
    {
      packages.${system} = {
        blender-mcp = blenderMcp;
      };
      legacyPackages.${system} = {
        gtkThemes = lib.mapAttrs (
          name: _:
          let
            theme = builtins.fromJSON (builtins.readFile ./nix/themes/${name}/theme.json);
          in
          gtkThemeFromScheme {
            scheme = {
              inherit (theme) slug;
              palette = builtins.mapAttrs (_: builtins.replaceStrings [ "#" ] [ "" ]) theme.palette;
            };
          }
        ) (lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./nix/themes));
        mascot3d = inputs.self.nixosConfigurations.joyboy.pkgs.callPackage ./nix/packages/mascot3d { };
        qs-shader-swap = inputs.self.nixosConfigurations.joyboy.pkgs.callPackage ./nix/packages/qs-shader-swap { };
      };
      nixosConfigurations = {
        "joyboy" = lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit inputs;
          };
          modules = [
            # inputs.nixpkgs-xr.nixosModules.nixpkgs-xr
            ./nix/joyboy/configuration.nix
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.backupFileExtension = "hm-backup";
              home-manager.extraSpecialArgs = {
                inherit inputs gtkThemeFromScheme;
              };
              home-manager.users.ianh.imports = [
                ./nix/home-manager/home.nix
              ];
            }
          ];
        };
      };
    };
}
