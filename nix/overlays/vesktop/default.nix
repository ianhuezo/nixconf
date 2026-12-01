final: prev:
let
  electron_45 =
    ((final.callPackage "${final.path}/pkgs/development/tools/electron/binary/generic.nix" { })
      "45.5.0"
      {
        x86_64-linux = "36b44cd0c3d355ee74557bea2353e4539f96e1a09733a52a052bd093134a6142";
        headers = "f9bd9609f627a137b76275b5834580c31db58c208f8c7d60625e71015e8b0d2f";
      }
    ).overrideAttrs
      (oldAttrs: {
        postFixup = builtins.head (final.lib.splitString "# patch libANGLE" oldAttrs.postFixup) + ''
          rm "$out/libexec/electron/libvulkan.so.1"
          ln -s -t "$out/libexec/electron" "${final.lib.getLib final.vulkan-loader}/lib/libvulkan.so.1"
        '';
      });
in
{
  vesktop = (prev.vesktop.override { electron_43 = electron_45; }).overrideAttrs (finalAttrs: oldAttrs: {
    version = "1.7.2";
    src = final.fetchFromGitHub {
      owner = "Vencord";
      repo = "Vesktop";
      rev = "v${finalAttrs.version}";
      hash = "sha256-BvUcoCNUj+O5Qs3V2V4hvZJI6RwcxfmwmPFNYNQXX4U=";
    };
    pnpmDeps = final.fetchPnpmDeps {
      inherit (finalAttrs)
        pname
        version
        src
        patches
        ;
      pnpm = final.pnpm_11;
      fetcherVersion = 4;
      hash = "sha256-5p6YlhwN8k/8sfJvdg+VllQhG1B1dmKyH8BP5elVjCA=";
    };
    buildInputs = oldAttrs.buildInputs ++ [
      final.libx11
      final.libxrandr
      final.libxtst
      final.libxt
    ];
    patches = (oldAttrs.patches or [ ]) ++ [ ./fix-youtube-embeds.patch ];
    postPatch = ''
      cp ${../../../dotfiles/assets/frieren/frieren-dance.webp} static/splash.webp
    '';
  });
}
