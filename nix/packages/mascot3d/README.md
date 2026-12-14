# mascot3d

A small Qt Quick plugin (`import Mascot3D`) that renders an animated glTF model inside quickshell. It replaces Qt Quick 3D, which cost about 60 MB more per process and needed an offline conversion step. Usage and the `mascot.json` format are in `dotfiles/quickshell/mascots/README.md`.

## Layout

| file | role |
|---|---|
| `src/GltfModel.{h,cpp}` | loads glTF with cgltf on a worker thread: packed vertex buffers, textures, skins, animation channels, and animation bounds for framing. `Model::pose()` evaluates the skeleton. |
| `src/Settings.{h,cpp}` | `Settings::fromMap` parses the `mascot.json` map. `Rig::resolve` turns its names (clips, bones) into indices once per model or settings change. |
| `src/GltfMascot.{h,cpp}` | the QML item, `GltfMascot { source; settings; playing }`, plus `GltfNode`, the OpenGL scene-graph node. It also reads per-mascot shader files and watches them for edits. |
| `src/MascotNode.{h,cpp}` | the node base both backends share: `sync` from the item, and `mascot::frame`, which evaluates the pose, camera framing, lights and effect anchors once per frame. |
| `src/VulkanNode.cpp` | the Vulkan scene-graph node, used when quickshell runs with `QSG_RHI_BACKEND=vulkan`. It records into Qt's frame command buffer and compiles shaders to SPIR-V at runtime with shaderc. |
| `shaders/` | built-in shaders, embedded as Qt resources: `skin.vert` (GPU skinning), `material.glsl` (material inputs and helpers), `material.frag` (default look), `billboard.vert` and `effect.glsl` (effect quads), `vulkan.glsl` (the Vulkan uniform block and push constants). Each declares its inputs twice, under `#ifdef VULKAN` and as GLSL ES 3.00 for OpenGL. |
| `CMakeLists.txt`, `default.nix` | `qt_add_qml_module`; cgltf v1.15 is fetched into `src/` in `postPatch`. |

`dotfiles/quickshell/components/MascotModel.qml` is the only QML that imports the plugin. It forwards the parsed `mascot.json` as `settings`. The home-manager quickshell module wraps quickshell so this plugin is on `NIXPKGS_QT6_QML_IMPORT_PATH`.

## Frame flow

1. A `QTimer` at `fps` advances time and calls `update()`, but only while `playing` and visible. Paused means no timer, no frames and no GPU work.
2. `updatePaintNode` → `MascotNode::sync` copies time, the resolved `Rig` and settings scalars to the render thread.
3. `preprocess` on the node evaluates the pose and uploads the joint palette to a UBO. It draws into a 4× MSAA target, resolves into a texture, and the node shows that texture. `updatePaintNode` creates a `GltfNode` on OpenGL and a `VulkanNode` on Vulkan; any other backend draws nothing.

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
- **Vulkan.** Same passes and blend/depth state as OpenGL, in one render pass with a 4× MSAA colour and depth target resolved into the texture Qt samples. The projection is corrected to Vulkan clip space (Y down, depth 0–1), so winding and texture orientation match without flipping. Frame constants (view-projection, lights, time) live in one dynamic UBO and joint palettes in one per skin, each with a slot per frame in flight; per-draw values are push constants. Pipelines are created lazily per vertex layout × blend × cull mode. Replaced resources are destroyed only after the frames that used them finish.

Cost for Rem at 300×320 and 30 fps: about 2% of one core, +24 MiB VRAM and +7 MB RAM. Paused costs 0% CPU. Uncapped 240 fps would be about 4× the CPU. On OpenGL quickshell renders every window on its GUI thread, so all of that lands there (1.3% of a core); on Vulkan it runs on the mascot window's render thread and the GUI thread only ticks the timer (0.25%).

## Building and testing without a rebuild

`/etc/nixos#mascot3d` is the same derivation the home-manager wrapper installs, so its dev shell has the exact Qt quickshell links. Build in a scratch directory, then run a scratch quickshell config that imports `Mascot3D` directly (quickshell only allows imports inside its config folder). Use the *unwrapped* quickshell binary: the wrapped one puts the installed plugin first on the import path.

```sh
cp -r nix/packages/mascot3d /tmp/m3d && curl -Lo /tmp/m3d/src/cgltf.h https://raw.githubusercontent.com/jkuhlmann/cgltf/v1.15/cgltf.h
nix develop /etc/nixos#mascot3d -c cmake -S /tmp/m3d -B /tmp/m3d-build
nix develop /etc/nixos#mascot3d -c cmake --build /tmp/m3d-build -j
QML2_IMPORT_PATH=/tmp/m3d-build/qml <unwrapped quickshell> -p <scratch shell.qml>
```

New source files must be tracked (`git add -N`) before `nix build /etc/nixos#mascot3d` or a rebuild can see them. To test the Vulkan path, put `//@ pragma Env QSG_RHI_BACKEND=vulkan` in the scratch shell and run with `QSG_RHI_DEBUG_LAYER=1 VK_ADD_LAYER_PATH=$(nix build --no-link --print-out-paths nixpkgs#vulkan-validation-layers)/share/vulkan/explicit_layer.d` for validation; Qt's own device creation logs two warnings that aren't ours. With `playing: false` both backends render the same frame, so `compare -metric AE` between screenshots catches backend drift. Layer-shell test windows sit 54 px lower than their margins because of the bar's exclusive zone; check `hyprctl layers -j` before taking screenshots.
