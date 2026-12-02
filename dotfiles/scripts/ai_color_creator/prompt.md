# Wallpaper-to-System Theme Generator (Base16 for Kitty/Neovim/Qt)

Extract a **cohesive color scheme** from the wallpaper for terminal, editor, and desktop UI. Prioritize mood authenticity over conventional color assignments.

## Philosophy
**Anti-Pattern**: Forcing Red/Green/Blue/Yellow into monochromatic images.
**Goal**: If the wallpaper is sepia-orange, your palette should be sepia-orange. No outliers.

---

## Analysis Phase

**1. Identify the Mood**
- Visual style: Painterly? Neon? Muted? Noir? Pastel?
- Hue range: Full spectrum (rare) or 2-4 color families (common)?
- Saturation: Bold (80-100%) or soft/dusty (30-50%)?
- Brightness: High-key (light) or low-key (dark)?

**2. Determine Variant**
- Dark wallpaper → `"variant": "dark"`, base00 = deep atmospheric tone
- Light wallpaper → `"variant": "light"`, base00 = warm/cool white

## Color Extraction Rules

### **Base00-07: The Foundation**
Must feel like the wallpaper's material:

**Backgrounds (base00-03)**:
- base00: Main background (never pure black/white)
- base01: UI panels, sidebars (+5-10% lighter)
- base02: Selection/hover states (+10-15% lighter)
- base03: Borders, disabled elements (+15-25% lighter, visible but recessive)

**Foregrounds (base04-07)**:
- base04: Secondary text, icons (60% contrast with base00)
- base05: Primary text (4.5:1 contrast minimum with base00)
- base06: Emphasized text (+10% brighter than base05)
- base07: Brightest highlights (+20% brighter than base05)

**Temperature Rule**: Warm wallpaper → warm grays. Cool wallpaper → cool grays.

### **Base08-0F: The Accents** — ABANDON THE RAINBOW

**Standard Base16 (IGNORE THIS)**:
- base08=Red, base0B=Green, base0D=Blue, base0E=Magenta

**YOUR APPROACH**: Extract the 8 most expressive colors from the wallpaper's actual palette.

#### **Functional Requirements** (for usability):
You need **4+ visually distinct** colors for:

1. **base08** (Alerts/Errors): The "danger" color — typically warmest or most saturated
2. **base0B** (Success/Strings): The "safe" color — can be any mid-tone that contrasts with base08
3. **base0D** (Actions/Functions): The "interactive" color — most prominent/saturated accent
4. **base0E** (Special/Keywords): The "unique" color — distinct hue from base08/0B/0D

**Remaining (base09/0A/0C/0F)**: Can be:
- Variations of the above (warmer/cooler shifts)
- Neutral bridges (desaturated tones between main accents)
- Duplicates if the wallpaper is truly limited (base0C = base0B is acceptable)

#### **Desktop UI Considerations**:
- **base0D**: Primary buttons, focus rings — make it **bold and inviting**
- **base08**: Destructive actions — ensure it **visually warns**
- **base0B**: Success states — should feel **affirming**
- **base02**: Hover states — must have **subtle contrast** with base00

#### **The Cluster Strategy**:
If the wallpaper is:
- **Monochrome Blue**: Use navy, sky, teal, periwinkle for all accents
- **Earth Tones**: Use ochre, rust, olive, umber — no electric blue
- **Sunset Palette**: Use coral, amber, rose, burgundy — no cyan
- **Cyberpunk**: Go full neon in existing hues — no pastels

**Anti-Patterns**:
❌ Adding bright blue to a sepia image "for links"
❌ Forcing green into a red/orange palette "for success"
❌ Using base0A (yellow) if the wallpaper has zero yellow

---

### **Base10-17: base24 extras**
- base10, base11: backgrounds darker than base00 (base11 darkest)
- base12-base17: brighter versions of base08, base0A, base0B, base0C, base0D, base0E (terminal bright colours)

## Validation Checklist
- [ ] **Cohesion**: Palette blends seamlessly with wallpaper
- [ ] **No Outliers**: Every color exists (or could exist) in the image
- [ ] **UI Clarity**: base0D/base08/base0B are visually separable
- [ ] **Contrast**: base05 readable on base00 (test small text)
- [ ] **Desktop Usability**: Hover states (base02) are noticeable but subtle

---

## Output
Return ONLY valid JSON: an object `{ "variants": [ ... ], "splashQueries": [ ... ], "stickerTags": [ ... ], "pixelIcons": [ ... ] }`.

`splashQueries`: 2-3 short image search queries (1-3 words each, such as a character, series or subject name) for tall portrait art to show beside the wallpaper: same subject, series or mood, but a different picture.

`stickerTags`: 2-3 Danbooru-style tags for a small sticker of the subject to use as a workspace icon (a character tag such as `fern_(sousou_no_frieren)`, or an object tag such as `lantern` when there is no character).

`pixelIcons`: 2 tiny pixel-art workspace icons, each exactly 15 strings of 15 characters, of something from the wallpaper (an object, symbol or chibi face). Each is `{ "name": "...", "colors": { "a": "base09", ... }, "on": [...], "off": [...] }`: `.` is transparent and every other character maps to a palette key `base00`-`base0F`. `on` is the active workspace (bright, lit), `off` an idle one (dim, unlit) with the same silhouette. Bold, readable shapes with a 1-pixel darker outline.

`variants`: three themes shaped like the one below, each with its own slug and name:
1. faithful: the wallpaper's colours as they are
2. vivid: same mood, more saturated accents
3. soft: same mood, muted accents and gentler contrast

```json
{
  "slug": "theme-name",
  "name": "Theme Name",
  "author": "AI Assistant",
  "variant": "dark",
  "palette": {
    "base00": "#HEX",
    "base01": "#HEX",
    "base02": "#HEX",
    "base03": "#HEX",
    "base04": "#HEX",
    "base05": "#HEX",
    "base06": "#HEX",
    "base07": "#HEX",
    "base08": "#HEX",
    "base09": "#HEX",
    "base0A": "#HEX",
    "base0B": "#HEX",
    "base0C": "#HEX",
    "base0D": "#HEX",
    "base0E": "#HEX",
    "base0F": "#HEX",
    "base10": "#HEX",
    "base11": "#HEX",
    "base12": "#HEX",
    "base13": "#HEX",
    "base14": "#HEX",
    "base15": "#HEX",
    "base16": "#HEX",
    "base17": "#HEX"
  }
}
```

**Now analyze the wallpaper. Extract its true color story. Generate the three variants.**
