pragma Singleton
import Quickshell
import QtQuick
import Quickshell.Io

Singleton {
    id: root

    property var theme: ({})
    property int loads: 0
    readonly property alias themePath: themeFile.path

    Component.onCompleted: {
        const slug = activeFile.text().match(/\.\/([\w-]+)\/theme\.json/)?.[1] ?? "frieren";
        if (loadTheme(`/etc/nixos/nix/themes/${slug}/theme.json`) && theme.wallpaper)
            Swww.updateWallpaper(theme.wallpaper, true, theme.wallpaperCrop);
    }

    function applyTheme(slug, wallpaper) {
        if (!loadTheme(`/etc/nixos/nix/themes/${slug}/theme.json`))
            return false;
        activeFile.setText(activeFile.text().replace(/\.\/[\w-]+\/theme\.json/, `./${slug}/theme.json`));
        if (wallpaper || theme.wallpaper)
            Swww.updateWallpaper(wallpaper || theme.wallpaper, false, theme.wallpaperCrop);
        return true;
    }

    FileView {
        id: activeFile
        path: "/etc/nixos/nix/themes/active.nix"
        blockAllReads: true
    }

    IpcHandler {
        target: "theme"

        function apply(slug: string): string {
            return root.applyTheme(slug, "") ? root.theme.name : "failed to load " + slug;
        }
    }

    // Store original colors for fallback
    readonly property QtObject defaultPalette: QtObject {
        // Background colors (darkest to lighter)
        readonly property color base00: "#0D121B"  // UI: Main window background, panel fills | Terminal: Default background
        readonly property color base01: "#111A2C"  // UI: Slightly lighter backgrounds (sidebars, cards) | Terminal: Lighter background (for selections, not commonly used)
        readonly property color base02: "#1A263B"  // UI: Selection backgrounds, hover states, input fields | Terminal: Selection background, highlighted text background
        readonly property color base03: "#2A3E5C"  // UI: Borders, separators, disabled elements | Terminal: Comments, invisibles, line highlighting

        // Foreground colors (darker to brightest text)
        readonly property color base04: "#6C8CB7"  // UI: Secondary text, placeholder text, icons | Terminal: Dark foreground (for prompts, secondary text)
        readonly property color base05: "#E0F2F7"  // UI: Primary text, main body content | Terminal: Default foreground (main text color)
        readonly property color base06: "#F0F8FA"  // UI: Emphasized text, headings | Terminal: Light foreground (not commonly used, for emphasis)
        readonly property color base07: "#FDFEFF"  // UI: Brightest text, important highlights | Terminal: Bright/bold text variants

        // Accent colors (semantic highlighting)
        readonly property color base08: "#F7768E"  // UI: Errors, destructive actions, alerts | Terminal: Red (errors, deletions, ANSI red)
        readonly property color base09: "#FF9E64"  // UI: Warnings, secondary CTAs, notifications | Terminal: Orange (warnings, special numbers, ANSI bright red)
        readonly property color base0A: "#B7C5D3"  // UI: Information highlights, search results | Terminal: Yellow (search, classes, ANSI yellow)
        readonly property color base0B: "#A0E6FF"  // UI: Success states, confirmations, growth | Terminal: Green (success, additions, strings, ANSI green)
        readonly property color base0C: "#89DDFF"  // UI: Info badges, links, auxiliary actions | Terminal: Cyan (escape codes, regex, ANSI cyan)
        readonly property color base0D: "#7AA2F7"  // UI: Primary actions (buttons), focus states, links | Terminal: Blue (functions, keywords, ANSI blue)
        readonly property color base0E: "#BB9AF7"  // UI: Special elements, tags, tertiary CTAs | Terminal: Magenta (variables, keywords, ANSI magenta)
        readonly property color base0F: "#BB9AF7"  // UI: Deprecated warnings, misc. highlights | Terminal: Brown/deprecated (constants, special chars, ANSI bright black)
    }

    // Current palette (modifiable)
    property QtObject palette: QtObject {
        property color base00: root.defaultPalette.base00
        property color base01: root.defaultPalette.base01
        property color base02: root.defaultPalette.base02
        property color base03: root.defaultPalette.base03
        property color base04: root.defaultPalette.base04
        property color base05: root.defaultPalette.base05
        property color base06: root.defaultPalette.base06
        property color base07: root.defaultPalette.base07
        property color base08: root.defaultPalette.base08
        property color base09: root.defaultPalette.base09
        property color base0A: root.defaultPalette.base0A
        property color base0B: root.defaultPalette.base0B
        property color base0C: root.defaultPalette.base0C
        property color base0D: root.defaultPalette.base0D
        property color base0E: root.defaultPalette.base0E
        property color base0F: root.defaultPalette.base0F
        property color base10: root.defaultPalette.base00
        property color base11: root.defaultPalette.base00
        property color base12: root.defaultPalette.base08
        property color base13: root.defaultPalette.base0A
        property color base14: root.defaultPalette.base0B
        property color base15: root.defaultPalette.base0C
        property color base16: root.defaultPalette.base0D
        property color base17: root.defaultPalette.base0E
    }
    readonly property var baseKeys: Array.from({ length: 24 }, (_, i) => "base" + i.toString(16).toUpperCase().padStart(2, "0"))
    readonly property var base24Fallback: ({ base10: "base00", base11: "base00", base12: "base08", base13: "base0A", base14: "base0B", base15: "base0C", base16: "base0D", base17: "base0E" })
    readonly property var paletteData: baseKeys.filter(k => k < "base10" || theme.palette?.[k]).map(k => ({ name: k, color: palette[k] }))

    function convertPaletteToArray(jsonPalette) {
        return baseKeys.filter(k => jsonPalette[k]).map(k => ({ name: k, color: jsonPalette[k] }));
    }

    FileView {
        id: themeFile
        blockAllReads: true  // Force reload when path changes
    }

    function loadTheme(path: string): bool {
        console.log("loadTheme() called with path:", path);
        try {
            themeFile.path = Qt.resolvedUrl(path);
            themeFile.reload();
            const themeData = JSON.parse(themeFile.text() || "{}");
            if (!themeData.palette) {
                console.warn("Invalid or missing theme:", path);
                return false;
            }
            root.theme = themeData;
            loads++;
            for (const key of baseKeys)
                palette[key] = themeData.palette[key] ?? themeData.palette[base24Fallback[key]] ?? palette[key];
            console.log("Theme loaded successfully:", path);
            Qt.callLater(() => {
                Kitty.updateColors();
                Mako.updateColors();
                Hyprland.updateColors();
                Neovim.updateColors();
                Gtk.updateColors();
                Sunbird.updateColors();
            });
            return true;
        } catch (error) {
            console.error("Error loading theme:", error.message);
            return false;
        }
    }
    function getBorderColor(backgroundColor) {
        // Convert color to RGB values (0-1 range)
        var r = backgroundColor.r;
        var g = backgroundColor.g;
        var b = backgroundColor.b;

        // Calculate relative luminance using sRGB formula
        function srgbToLinear(c) {
            return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
        }

        var rLinear = srgbToLinear(r);
        var gLinear = srgbToLinear(g);
        var bLinear = srgbToLinear(b);

        var luminance = 0.2126 * rLinear + 0.7152 * gLinear + 0.0722 * bLinear;

        // If base00 (background) is dark, use light border for dark colors
        // If base00 is light, use dark border for light colors
        var base00Luminance = getLuminance(palette.base00);
        var isBase00Dark = base00Luminance < 0.5;

        if (isBase00Dark) {
            // Dark theme - use light border for very dark colors
            return luminance < 0.1 ? "#666666" : "transparent";
        } else {
            // Light theme - use dark border for very light colors
            return luminance > 0.9 ? "#999999" : "transparent";
        }
    }

    function contrast(a, b) {
        const lum = hex => getLuminance({ r: parseInt(hex.slice(1, 3), 16) / 255, g: parseInt(hex.slice(3, 5), 16) / 255, b: parseInt(hex.slice(5, 7), 16) / 255 });
        const [hi, lo] = [lum(a), lum(b)].sort((x, y) => y - x);
        return (hi + 0.05) / (lo + 0.05);
    }

    function getLuminance(color) {
        var r = color.r;
        var g = color.g;
        var b = color.b;

        function srgbToLinear(c) {
            return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
        }

        var rLinear = srgbToLinear(r);
        var gLinear = srgbToLinear(g);
        var bLinear = srgbToLinear(b);

        return 0.2126 * rLinear + 0.7152 * gLinear + 0.0722 * bLinear;
    }
}
