{
  lib,
  stdenv,
  glslang,
  vulkan-headers,
}:

stdenv.mkDerivation {
  pname = "qs-shader-swap";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./swap.c
      ./shadow.vert
      ./shadow.frag
      ./color.vert
      ./color.frag
      ./cliprect.vert
      ./cliprect.frag
      ./mask.frag
    ];
  };

  nativeBuildInputs = [ glslang ];
  buildInputs = [ vulkan-headers ];

  buildPhase = ''
    runHook preBuild
    for f in *.vert *.frag; do
      glslangValidator -V --vn "''${f/./_}" -o "''${f/./_}.h" "$f"
    done
    $CC -O2 -Wall -shared -fPIC -fvisibility=hidden -o libqs_shader_swap.so swap.c
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 libqs_shader_swap.so $out/lib/libqs_shader_swap.so
    mkdir -p $out/share/vulkan/explicit_layer.d
    cat > $out/share/vulkan/explicit_layer.d/qs_shader_swap.json <<JSON
    {
      "file_format_version": "1.2.0",
      "layer": {
        "name": "VK_LAYER_QS_shader_swap",
        "type": "GLOBAL",
        "library_path": "$out/lib/libqs_shader_swap.so",
        "api_version": "1.4.0",
        "implementation_version": "1",
        "description": "Swaps effect shaders that wedge NVIDIA vkcf analysis for equivalents it skips"
      }
    }
    JSON
    runHook postInstall
  '';
}
