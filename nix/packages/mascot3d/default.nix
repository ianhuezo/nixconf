{
  lib,
  stdenv,
  cmake,
  fetchurl,
  libGL,
  pkg-config,
  shaderc,
  vulkan-headers,
  qt6,
}:

let
  cgltf = fetchurl {
    url = "https://raw.githubusercontent.com/jkuhlmann/cgltf/v1.15/cgltf.h";
    hash = "sha256-43iiHAhL8fKIu3md6Ce7JpBu+wJCVfHs8XBeoT8Rxuw=";
  };
in
stdenv.mkDerivation {
  pname = "mascot3d";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./CMakeLists.txt
      ./shaders
      ./src
    ];
  };

  postPatch = ''
    cp ${cgltf} src/cgltf.h
  '';

  nativeBuildInputs = [
    cmake
    pkg-config
  ];

  buildInputs = [
    libGL
    qt6.qtbase
    qt6.qtdeclarative
    shaderc
    vulkan-headers
  ];

  dontWrapQtApps = true;

  meta = {
    description = "QML GltfMascot item: loads glTF/VRM directly and renders it with GPU skinning";
  };
}
