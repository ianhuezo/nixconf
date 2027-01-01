{
  lib,
  stdenv,
  makeWrapper,
  writeText,
  writeShellScriptBin,
  blender,
  blenderMcpServer,
}:
let
  # Blender 5.2 loads extensions from $BLENDER_SYSTEM_EXTENSIONS/system/<id>.
  # ./server.nix ships the official Blender Lab add-on (with
  # blender_manifest.toml) under share/blender/scripts/addons/blender_mcp_addon.
  extensions = stdenv.mkDerivation {
    pname = "blender-mcp-extensions";
    version = blenderMcpServer.version or "1.0.3";
    dontUnpack = true;
    installPhase = ''
      mkdir -p "$out/system"
      ln -s ${blenderMcpServer}/share/blender/scripts/addons/blender_mcp_addon \
        "$out/system/blender_mcp_addon"
    '';
  };

  # Enabling the extension at startup makes the MCP bridge listen on
  # localhost:9876 in GUI sessions. Blender's `--online-mode` is required
  # because the add-on refuses to open a socket when online access is off.
  startup = writeText "blender-mcp-startup.py" ''
    import bpy

    try:
        bpy.ops.preferences.addon_enable(module="bl_ext.system.blender_mcp_addon")
    except Exception as exc:
        print(f"blender-mcp: could not enable add-on: {exc}")
  '';

  blenderPlain = writeShellScriptBin "blender-plain" ''
    exec ${blender}/bin/blender "$@"
  '';
in
stdenv.mkDerivation {
  pname = "blender-mcp";
  version = blender.version;

  nativeBuildInputs = [ makeWrapper ];

  dontUnpack = true;

  installPhase = ''
    mkdir -p "$out/bin"
    # `--python` goes last so user flags (e.g. --factory-startup) are parsed
    # before the add-on is enabled.
    cat > "$out/bin/blender" <<EOF
    #!${stdenv.shell}
    export BLENDER_SYSTEM_EXTENSIONS="${extensions}"
    exec ${blender}/bin/blender --online-mode "\$@" --python ${startup}
    EOF
    chmod +x "$out/bin/blender"
    makeWrapper ${blenderMcpServer}/bin/blender-mcp "$out/bin/blender-mcp" \
      --set BLENDER_PATH "${blenderPlain}/bin/blender-plain"
    cp ${blenderPlain}/bin/blender-plain "$out/bin/blender-plain"
  '';

  passthru = {
    inherit blender blenderMcpServer;
  };

  meta = {
    description = "Blender with the official Blender Lab MCP add-on enabled and its MCP server";
    homepage = "https://www.blender.org/lab/mcp-server/";
    license = lib.licenses.gpl3Plus;
    mainProgram = "blender";
    platforms = blender.meta.platforms;
  };
}
