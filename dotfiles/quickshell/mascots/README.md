# Mascots

A mascot is a character that sits on the desktop, above the wallpaper and below windows. It can be a 2D gif or webp, or an animated 3D glTF model. It only animates while the workspace on its monitor has no windows. Otherwise it renders nothing and costs no CPU or GPU.

Each mascot is a folder here:

```
mascots/
  <name>/
    mascot.json   what to load and how to show it (tracked)
    README.md     where the assets came from and how to rebuild them (optional)
    shaders/      the mascot's own material or effect shaders (optional, tracked)
    assets/       model, textures, gifs (git-ignored, see /etc/nixos/.gitignore)
```

## Selecting one

The active mascot is `name` in the `[mascot]` section of `dotfiles/quickshell_conf/quickshell.conf`. Use the folder name, or `none` for off:

```ini
[mascot]
 name = rem
```

You can also switch from a terminal or keybind. These write the same setting, and it applies live:

```sh
qs ipc -p /etc/nixos/dotfiles/quickshell/shell.qml call mascot select rem
qs ipc -p /etc/nixos/dotfiles/quickshell/shell.qml call mascot off
qs ipc -p /etc/nixos/dotfiles/quickshell/shell.qml call mascot current
qs ipc -p /etc/nixos/dotfiles/quickshell/shell.qml call mascot toggle   # bound to Super+Shift+M; toggles the last selected mascot
```

Saving a `mascot.json` also applies live, so you can tune values while watching the mascot.

## mascot.json

Relative paths in `source` resolve against the mascot's folder. `~/` and absolute paths also work. Keys you leave out use the defaults shown.

### Placement (every mascot)

| key | default | meaning |
|---|---|---|
| `source` | required | `.gif`/`.webp` for 2D, `.glb`/`.gltf`/`.vrm` for 3D |
| `screen` | first screen | output name, e.g. `"HDMI-A-1"` |
| `size` | `[200, 200]` | window size in pixels |
| `anchors` | `{ "bottom": 60, "right": 120 }` | edges to anchor to, with margins in pixels |
| `speed` | `1` | playback speed multiplier |

2D mascots need nothing else.

### 3D

| key | default | meaning |
|---|---|---|
| `fps` | `30` | frame cap while animating; it never renders faster than this |
| `textureSize` | `512` | textures are downscaled to at most this many pixels on load |
| `view.yaw` | `0` | degrees to turn the model around its vertical axis |
| `view.fill` | `0.9` | fraction of the window the model fills; framing is automatic |
| `lighting.ambient` | `#737373` | flat light added everywhere |
| `lighting.key` | `#999999` | directional light from the upper right |
| `lighting.unlit` | `false` | ignore lighting and show texture colours as they are |
| `shader` | built-in | your own material fragment shader, see [Shaders](#shaders) |

`lights` is a list of up to 4 point lights, each attached to a bone. They move with the animation:

| key | default | meaning |
|---|---|---|
| `bone` | required | bone the light follows |
| `offset` | `[0,0,0]` | position in that bone's space, in metres |
| `color` | `#ffb05a` | light colour |
| `radius` | `2.5` | reach, in metres; falls off to zero at the edge |
| `intensity` | `1` | strength |
| `flicker` | `0` | `0`-`1`: how much the strength wobbles, like a candle |

`effects` is a list of camera-facing quads attached to bones, each drawn by a shader you write, for flames, sparkles, glows and so on:

| key | default | meaning |
|---|---|---|
| `bone` | required | bone the effect follows |
| `offset` | `[0,0,0]` | anchor in that bone's space, in metres; the quad's bottom quarter hangs below it |
| `size` | `[0.1, 0.16]` | quad width and height, in metres |
| `color` | `#ffb05a` | passed to the shader as `uColor` |
| `shader` | required | effect fragment shader, see [Shaders](#shaders) |

`animation` controls what plays. Clip names can be written in full or by their last path segment (`weapon_crouch_idle` matches `models/.../clips/weapon_crouch_idle`):

| key | meaning |
|---|---|
| `clip` | base clip, looped; the model's first clip if missing |
| `additive.clip` | additive layer on top of the base, e.g. a game's aim pose |
| `additive.position` | `0`-`1` holds the additive clip at that point instead of playing it; aim clips are sweeps across look directions |
| `additive.weight` | additive strength, default `1` |
| `blend.clip` | second base clip blended against the first |
| `blend.additive` | additive layer for the second clip (same position and weight) |
| `blend.rate` | oscillates the blend at this many Hz; `0` uses `blend.weight` instead |
| `blend.range` | how far the oscillation goes towards the second clip, `0`-`1` |
| `blend.weight` | fixed blend amount when `rate` is 0 |
| `blend.bones` | `{ "bone": factor }`: only these subtrees blend, scaled by factor; a negative factor reverses the motion; empty blends the whole body |
| `stabilize` | bones that keep their world orientation from before the additive layer, e.g. to keep a head level while the body leans |
| `attachments` | `{ "bone": "target" }`: each frame, bone takes target's world transform; use it for props parented to the root that should stay in a hand |

`mascots/rem/mascot.json` uses most of these.

## Shaders

Shader files live in the mascot's folder (e.g. `mascots/<name>/shaders/`), are referenced relative to it, and are GLSL ES 3.00. The same file works on both of quickshell's renderers: OpenGL compiles it as is, and on Vulkan (`QSG_RHI_BACKEND=vulkan` in `shell.qml`) the plugin compiles it to SPIR-V with shaderc. You only write a `main()`; the plugin prepends `#version`, precision and every declaration below. They reload as soon as you save. If one fails to compile, the error goes to quickshell's log with line numbers from your file, and the mascot falls back to the built-in look (or skips the effect).

**Material shaders** (`"shader"`) run for every pixel of the model. Available:

| name | what |
|---|---|
| `vUv`, `vNormal`, `vPosition` | texture coordinate, normal and position (in view-aligned model space) |
| `baseColor()` | material colour times texture, with alpha mask/blend handled |
| `emissive()` | emissive colour times emissive texture |
| `lighting(n)` | ambient + key light + all `lights` for normal `n` |
| `pointLight(i, n)` | just light `i` (`0` to `uLightCount - 1`) |
| `finish(rgb, alpha)` | rolls highlights above 1.0 towards white and premultiplies; assign it to `fragColor` |
| `uTime` | seconds; stops while paused |
| `uUnlit`, `uAmbient`, `uLightColor`, `uLight` | the `lighting` settings |

The built-in material is:

```glsl
void main()
{
    vec4 color = baseColor();
    vec3 light = uUnlit ? vec3(1.0) : lighting(normalize(vNormal));
    fragColor = finish(color.rgb * light + emissive(), color.a);
}
```

A 3-band toon look is one changed line: `vec3 light = floor(lighting(normalize(vNormal)) * 3.0 + 0.5) / 3.0;`.

**Effect shaders** (`effects[].shader`) draw one quad. Available: `vUv` (`x` from -1 to 1 across, `y` from 0 at the bottom to 1 at the top), `uTime`, and `uColor`. Write premultiplied colour to `fragColor`. `mascots/rem/shaders/flame.frag` is a complete example.

## Adding a mascot

2D:

1. `mkdir -p mascots/<name>/assets` and put the gif or webp in `assets/`.
2. Write `mascot.json` with `source`, `size` (the gif's pixel size looks sharpest) and `anchors`.
3. `qs ipc ... call mascot select <name>`.

3D:

1. Get a glTF 2.0 model (`.glb`, `.gltf` plus `.bin`, or `.vrm`). It should be skinned and have its animations baked in. Sketchfab "animated" downloads, Mixamo exports converted to glb in Blender, and game rips all work. VRM files have no animations of their own.
2. Put it in `assets/`, write `mascot.json` with `source`, `size`, `anchors` and `animation.clip`, and select it.
3. Turn it with `view.yaw` until it faces you, then tune the rest live.

To list a model's clips and bones (for `.gltf`, run the `jq` part on the file directly):

```sh
glb=assets/model.glb
len=$(od -An -t u4 -j 12 -N 4 "$glb" | tr -d ' ')
dd if="$glb" bs=1 skip=20 count="$len" 2>/dev/null | jq -r '.animations[].name'
dd if="$glb" bs=1 skip=20 count="$len" 2>/dev/null | jq -r '.skins[0].joints[] as $j | .nodes[$j].name'
```

FBX, morph targets (face blend shapes) and PBR metal/roughness aren't supported by the built-in material, which renders base colour, emissive, the key light and any `lights`. A custom `shader` can do more with what it's given.

## Troubleshooting

- **Nothing shows.** Check that `name` isn't `none` and that the workspace on that monitor is empty. Then check `qs log -p /etc/nixos/dotfiles/quickshell/shell.qml | grep -i mascot`.
- **`module "Mascot3D" is not installed`.** The plugin isn't in this quickshell. Rebuild, then restart quickshell (a hot reload doesn't reload plugins).
- **`mascot.json is not valid JSON`.** Fix the syntax; it reloads on save.
- **Model is tiny, huge or off-centre.** Framing comes from the animation's bounds. Adjust `view.fill`, and check `animation.clip` names a clip that exists.

## Cost

Measured for Rem, 300×320 at 30 fps: about 2% of one core and +24 MiB VRAM / +7 MB RAM while animating; 0% CPU when paused. A gif costs about 1% CPU while playing. The renderer and its internals are documented in `nix/packages/mascot3d/README.md`.
