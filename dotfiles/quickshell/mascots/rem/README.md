# Rem (Deadlock)

Rem doing the "6-7", rebuilt from Deadlock's own animation clips. The assets are Valve's, so they live in the git-ignored `assets/` folder and have to be re-extracted on a new machine or after a Deadlock update breaks them.

## Extracting the assets

You need ValveResourceFormat **21.2 or newer**. The nixpkgs `source2viewer-cli` (19.2) fails on current Deadlock files with `Unknown KVType 26`. Use the Linux CLI release instead:

```sh
cd /tmp && curl -LO https://github.com/ValveResourceFormat/ValveResourceFormat/releases/latest/download/cli-linux-x64.zip
nix shell nixpkgs#unzip -c unzip -o cli-linux-x64.zip
```

It runs through nix-ld. Don't use `steam-run`: its sandbox can't see most of `/tmp`. Export the model with only the clips the 6-7 needs:

```sh
VPK=~/.local/share/Steam/steamapps/common/Deadlock/game/citadel/pak01_dir.vpk
OUT=/tmp/rem-export
DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 /tmp/Source2Viewer-CLI -i "$VPK" -d \
  -f models/heroes_wip/familiar/familiar_wip.vmdl_c -o "$OUT" \
  --gltf_export_format glb --gltf_export_materials --gltf_textures_adapt \
  --gltf_export_animations \
  --gltf_animation_list "out_of_combat_stand_idle,weapon_crouch_idle,aim_out_of_combat_idle_down,aim_crouch_down" \
  --gltf_mesh_list "familiar,clothes,weapon,pillow,head"
mkdir -p assets && cp "$OUT"/models/heroes_wip/familiar/{familiar_wip.glb,*.png} assets/
```

Things that bite:

- **Use `familiar_wip`, not `familiar`.** The shipping `familiar.vmdl_c` exports with every vertex weighted 100% to the pelvis, presumably a vertex encoding VRF can't decode yet. The whole mesh then moves rigidly and the arms and hat never bend. The WIP model ships alongside it, has a fuller rig (283 bones, including hat and pillow) and exports correctly.
- **Keep `--gltf_mesh_list`.** Without it, every body-group variant is drawn on top of the others: closed eyes over open ones, duplicate 8-influence body and clothes, the balloon pillow.
- **Rem's code name is `familiar`.** It's `hero_familiar` in `resource/localization/citadel_gc_hero_names/*_english.txt`.

To see every clip: `Source2Viewer-CLI -i "$VPK" --vpk_list | grep heroes_wip/familiar/clips/`.

## How the 6-7 is built

In game you get the 6-7 by waiting for Rem's out-of-combat idle, looking slightly right and down, and spamming crouch. `mascot.json` reproduces that:

| setting | why |
|---|---|
| `clip: out_of_combat_stand_idle` | the idle with the pillow |
| `blend.clip: weapon_crouch_idle`, `rate: 3.2`, `range: 0.6` | crouch spam: oscillates 60% of the way to the crouch pose, 3.2 times a second |
| `blend.bones: clavicle_R/L` | only the arms blend; blending the whole body makes both hands drop together |
| `blend.bones: neck_0: -1` | the head dips in rhythm instead of tilting up |
| `additive` / `blend.additive` aim clips at `position: 0.35` | looking down and to one side, which moves the candle off-centre |
| `stabilize: neck_0` | keeps the head level against the look-down tilt |
| `attachments: weapon → weapon_target_hand_R` | the candle hangs off the skeleton root; in game the hand's weapon target places it |
| `lights` and `effects` on `weapon` at `[0, 0.218, 0.207]` | the wick, found from the candle vertices weighted to `weapon` |
| light `color`, `radius: 5.08` | from `particles/abilities/familiar/familiar_ambient_candle_light.vpcf`: colour (84,199,228), radius 200 units × 0.0254 m; this light is what tints Rem blue |
| effect `shader: shaders/flame.frag` | the candle flame, a procedural teardrop in Rem's own folder, coloured from the game's flame-rope gradient |

The aim clips are additive and store a left-to-right sweep. The game samples them by look direction, which is why `position` holds them at one point instead of playing them.
