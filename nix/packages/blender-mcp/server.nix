{
  lib,
  fetchurl,
  python3Packages,
}:

python3Packages.buildPythonPackage (finalAttrs: {
  pname = "blender-mcp";
  version = "1.0.3";

  strictDeps = true;

  # The /archive/... URL sits behind a Cloudflare browser challenge; the Gitea
  # API serves the same tag tarball to curl without it.
  src = fetchurl {
    url = "https://projects.blender.org/api/v1/repos/lab/blender_mcp/archive/v${finalAttrs.version}.tar.gz";
    hash = "sha256-jcHddDN1WFe9KuNUIPjPT1nNxhhG0adUFmWcNP0XyXI=";
  };

  preConfigure = ''
    cd mcp
  '';

  pyproject = true;
  build-system = [ python3Packages.setuptools ];

  # Upstream declares `mcp[cli]>=1.2.0,<2`; our nixpkgs pins mcp 1.29.0, so
  # add the cli extra's dependencies explicitly.
  dependencies = with python3Packages; [
    docutils
    mcp
    pyyaml
    python-dotenv
    typer
  ];

  # The add-on lives next to mcp/ in the source tree; ship it so the Blender
  # wrapper can load it as a system extension.
  postInstall = ''
    addon_out="$out/share/blender/scripts/addons/blender_mcp_addon"
    mkdir -p "$(dirname "$addon_out")"
    cp -r ../addon/blender_mcp_addon "$addon_out"
  '';

  # Upstream tests overwrite PYTHONPATH for the server subprocess, which drops
  # every Nix-provided dependency. Append instead.
  postPatch = ''
    substituteInPlace tests/test_mcp_server.py \
      --replace-fail \
      'env["PYTHONPATH"] = os.path.join(_REPO_DIR, "mcp")' \
      'env["PYTHONPATH"] = os.pathsep.join([_MCP_DIR, env.get("PYTHONPATH", "")])'
    substituteInPlace tests/test_tool_listing.py \
      --replace-fail \
      'env["PYTHONPATH"] = os.path.join(_REPO_DIR, "mcp")' \
      'env["PYTHONPATH"] = os.pathsep.join([os.path.join(_REPO_DIR, "mcp"), env.get("PYTHONPATH", "")])'
  '';

  nativeCheckInputs = with python3Packages; [
    pytestCheckHook
    pytest-asyncio
  ];

  doCheck = true;

  preCheck = ''
    cd ..
    export HOME="$TMPDIR"
  '';

  # Needs a live Blender GUI; cannot run in the build sandbox.
  disabledTestPaths = [ "tests/test_blender_mcp_with_blender.py" ];

  pythonImportsCheck = [ "blmcp" ];

  meta = {
    description = "Official Blender Lab MCP server for Blender";
    homepage = "https://www.blender.org/lab/mcp-server/";
    changelog = "https://projects.blender.org/lab/blender_mcp/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.gpl3Plus;
    mainProgram = "blender-mcp";
    platforms = lib.platforms.all;
  };
})
