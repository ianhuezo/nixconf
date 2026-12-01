# mascot3d

A small Qt Quick plugin (`import Mascot3D`) that renders an animated glTF model inside quickshell. It replaces Qt Quick 3D, which cost about 60 MB more per process and needed an offline conversion step. Usage and the `mascot.json` format are in `dotfiles/quickshell/mascots/README.md`.

## Layout

| file | role |
|---|---|
| `src/GltfModel.{h,cpp}` | loads glTF with cgltf on a worker thread: packed vertex buffers, textures, skins, animation channels, and animation bounds for framing. `Model::pose()` evaluates the skeleton. |
| `src/Settings.{h,cpp}` | `Settings::fromMap` parses the `mascot.json` map. `Rig::resolve` turns its names (clips, bones) into indices once per model or settings change. |
| `src/GltfMascot.{h,cpp}` | the QML item, `GltfMascot { source; settings; playing }`, plus `GltfNode`, the scene-graph node that does the GL work. It also reads per-mascot shader files and watches them for edits. |
| `shaders/` | built-in GLSL ES 3.00, embedded as Qt resources: `skin.vert` (GPU skinning), `material.glsl` (material inputs and helpers), `material.frag` (default look), `billboard.vert` and `effect.glsl` (effect quads) |
| `CMakeLists.txt`, `default.nix` | `qt_add_qml_module`; cgltf v1.15 is fetched into `src/` in `postPatch`. |

`dotfiles/quickshell/components/MascotModel.qml` is the only QML that imports the plugin. It forwards the parsed `mascot.json` as `settings`. The home-manager quickshell module wraps quickshell so this plugin is on `NIXPKGS_QT6_QML_IMPORT_PATH`.

## Frame flow

1. A `QTimer` at `fps` advances time and calls `update()`, but only while `playing` and visible. Paused means no timer, no frames and no GPU work.
2. `updatePaintNode` → `GltfNode::sync` copies time, the resolved `Rig` and settings scalars to the render thread.
3. `GltfNode::preprocess` evaluates the pose and uploads the joint palette to a UBO. It draws into a 4× MSAA FBO, resolves into a texture, and the node shows that texture.

It renders exactly one frame per `update()`. Don't switch to `QQuickFramebufferObject`: it marks its node dirty after rendering, which schedules a second frame every time.

## Pose evaluation (`Model::pose`)

The steps run in this order:

1. **Base clip.** Translation, rotation and scale channels; linear, step and cubic-spline interpolation.
2. **Additive layer.** Rotation only, multiplied onto the base. Channels whose keys rotate more than ~90° are flagged `absolute` at load and skipped. These are root/pelvis channels where the exporter baked its Z-up→Y-up conversion into the clip.
3. **Blend.** A second layer (its own base plus additive) is blended per bone by `blendScale`. Negative factors reverse the motion. `QQuaternion::slerp` clamps t<0, so those use an inverse-delta slerp.
4. **Stabilize.** The listed bones get the world rotation they'd have without the additive layers.
5. **Attachments.** The bone takes the target's world transform; its children follow.

## Rendering

- **Vertices.** 24–36 bytes: float position, 2_10_10_10 normal, float UV, u8/u16 joints, unorm8 weights. Indices are u16 when they fit. The CPU copies are freed after upload.
- **Skinning.** In the vertex shader, from a std140 UBO of `mat4[MAX_JOINTS]`. `MAX_JOINTS` is pinned at 256 so the shader text never changes. A new variant misses NVIDIA's shader cache, and a cold compile keeps about 25 MB of compiler memory for the session.
- **Lighting.** Ambient plus one key light plus up to 4 bone-attached point lights (`MAX_LIGHTS`), then emissive. Highlights above 1.0 desaturate towards white, roughly what HDR tonemapping does in-game, which is what keeps Rem's eyes white. Output is premultiplied alpha.
- **Custom shaders.** A mascot can replace `main()` of the material shader. A material program is `#version` + `#define MAX_JOINTS/MAX_LIGHTS` + `material.glsl` + the mascot's file (or `material.frag`). A `#line 1` before the mascot's code makes compile errors point at its own lines. If that fails to compile or link, the built-in material is used instead. Sources are read on the GUI thread whenever settings change or a watched file changes, and a revision counter tells the render thread to recompile.
- **Effects.** One camera-facing quad per effect, generated from `gl_VertexID` with an empty VAO (`billboard.vert`). Each is drawn with its mascot-supplied fragment shader after the model, with depth test and no depth write. The plugin itself contains no effect looks; Rem's flame lives in `mascots/rem/shaders/flame.frag`.
- **Textures.** Decoded with `QImage` and downscaled to `textureSize`, with mipmaps. Only base-colour and emissive maps are used.

Cost for Rem at 300×320 and 30 fps: about 2% of one core, +24 MiB VRAM and +7 MB RAM. Paused costs 0% CPU. Uncapped 240 fps would be about 4× the CPU.

## Building and testing without a rebuild

Build in a scratch directory against the exact Qt quickshell uses, then run a scratch quickshell config. Use the *unwrapped* quickshell binary: the wrapped one puts the installed plugin first on the import path.

```sh
P=$(nix eval --raw nixpkgs#qt6.qtbase); D=$(nix eval --raw nixpkgs#qt6.qtdeclarative); G=$(nix eval --raw nixpkgs#libGL.dev)
cp -r nix/packages/mascot3d /tmp/m3d && curl -Lo /tmp/m3d/src/cgltf.h https://raw.githubusercontent.com/jkuhlmann/cgltf/v1.15/cgltf.h
nix shell nixpkgs#cmake -c cmake -S /tmp/m3d -B /tmp/m3d-build -DCMAKE_PREFIX_PATH="$P;$D;$G" -DQT_ADDITIONAL_PACKAGES_PREFIX_PATH="$D"
nix shell nixpkgs#cmake -c cmake --build /tmp/m3d-build -j
QML2_IMPORT_PATH=/tmp/m3d-build/qml <unwrapped quickshell> -p <scratch shell.qml>
```

The nixpkgs paths must be the flake's (`builtins.getFlake "/etc/nixos"`), so the plugin links the same qtbase as quickshell. Layer-shell test windows sit 54 px lower than their margins because of the bar's exclusive zone; check `hyprctl layers -j` before taking screenshots.
