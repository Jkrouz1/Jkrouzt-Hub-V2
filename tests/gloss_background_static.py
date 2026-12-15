#!/usr/bin/env python3
"""Static integration checks for the Gloss/Bokeh background renderer."""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
read = lambda rel: (ROOT / rel).read_text(encoding="utf-8")
policy = read("Core/EffectPolicy.luau")
store = read("Core/ThemeStore.luau")
dispatcher = read("UI/Constellation.luau")
renderer = read("UI/GlossBackground.luau")
editor = read("UI/ThemeEditor.luau")
manager = read("UI/EffectManager.luau")
panel = read("UI/EffectsPanel.luau")
checks = {
    "Gloss is a selectable background style": '"Image", "Gloss"' in policy and 'Gloss = "Gloss"' in policy,
    "Bokeh aliases normalize to Gloss": 'Bokeh = "Gloss"' in policy and 'BokehBackground = "Gloss"' in policy,
    "Gloss settings have bounded defaults and ranges": 'Gloss = { Density = 28, AnimatedCount = 18' in store and 'Gloss = { Density = { 8, 32 }' in store,
    "Gloss settings normalize and persist through ThemeStore source map": 'Gloss = { "Gloss", "Bokeh", "BokehBackground" }' in store,
    "Constellation dispatcher routes Gloss to its own renderer": 'ctx.Require("UI/GlossBackground").Mount' in dispatcher,
    "Gloss uses a bounded reusable orb pool": 'MAX_ORBS, MAX_DUST, MAX_HAZE = 32, 40, 6' in renderer and 'for index = 1, MAX_ORBS do' in renderer,
    "Gloss combines animated and static lights": 'AnimatedCount' in renderer and 'if orb.Animated then' in renderer,
    "Static bokeh lights are not rewritten on animation ticks": 'if not orb.Animated and not needsDraw then' in renderer and 'image.Visible = visible' not in renderer,
    "Gloss uses the shared EffectManager instead of a private loop": 'manager:Register(effect, scope)' in renderer and 'RunService' not in renderer and 'RenderStepped' not in renderer,
    "Gloss obeys the shared reduced-motion and visibility policy": 'Policy.BackgroundMode(policy, "Gloss", preview)' in renderer and 'IsVisible = function()' in renderer,
    "Gloss degrades and restores quality without losing saved settings": 'qualityAnimatedLimit' in renderer and 'effect.ResetQuality' in renderer,
    "Gloss renderer updates custom-theme preview values": 'local function update(nextSettings, colors)' in renderer and 'return { Canvas = canvas, Handle = handle, Update = update' in renderer,
    "Theme Editor exposes Gloss": '"Image", "Gloss"' in editor,
    "Background selector preview uses the shared dispatcher": 'BackgroundMount.Mount' in panel,
    "Effect manager validates and schedules effect steps": 'VisualContract.ValidateEffect(effect)' in manager and 'entry.Effect.Step, elapsed' in manager,
    "Bokeh texture is packaged": (ROOT / "Assets/UI/Effects/bokeh-orb.png").is_file(),
    "Bokeh texture has a strong soft-light alpha profile": Image.open(ROOT / "Assets/UI/Effects/bokeh-orb.png").getchannel("A").getextrema()[1] >= 220,
    "Bokeh uses a wide size distribution with small foreground specks": "Radius = 0.02 + (hash(index, 3) ^ 1.6) * 0.2" in renderer and "10, 260" in renderer,
    "Gloss palette includes blue, cyan, teal, warm, and white light": all(token in renderer for token in ["rgb(42, 151, 255)", "rgb(40, 218, 238)", "rgb(67, 205, 190)", "rgb(255, 202, 164)"]),
    "Gloss exposes selectable shapes with Mixed default": 'Shape = 1' in renderer and 'local SHAPES = { "Mixed", "Orb", "Ring", "Hexagon", "Rounded", "Droplet", "Speck" }' in renderer,
    "Gloss shape and mood changes are applied through update": 'normalizeChoice(nextSettings.Shape, SHAPES, DEFAULTS.Shape)' in renderer and 'normalizeChoice(nextSettings.Mood, MOODS, DEFAULTS.Mood)' in renderer,
    "Choice settings accept persisted indexes and legacy names": 'if type(value) == "string" then' in renderer and 'math.floor(clamp(number, 1, #list) + 0.5)' in renderer,
    "Native fallback keeps rim and glint when a texture is missing": 'Name = "GlossGlint"' in renderer and 'Components.Stroke(WHITE, 1, 1)' in renderer and 'paintFallback(orb, kind' in renderer,
    "Hexagon, rounded tile, droplet and ring have their own textures": all((ROOT / f"Assets/UI/Effects/{n}.png").is_file() for n in ["bokeh-ring", "bokeh-hex", "bokeh-tile", "bokeh-drop", "bokeh-haze"]) and all(t in renderer for t in ["bokeh-ring.png", "bokeh-hex.png", "bokeh-tile.png", "bokeh-drop.png", "bokeh-haze.png"]),
    "Shape textures are RGBA with a visible rim and translucent body": all(Image.open(ROOT / f"Assets/UI/Effects/{n}.png").mode == "RGBA" and 160 <= Image.open(ROOT / f"Assets/UI/Effects/{n}.png").getchannel("A").getextrema()[1] for n in ["bokeh-ring", "bokeh-hex", "bokeh-tile", "bokeh-drop", "bokeh-haze"]),
    "Mixed shapes skip Speck; the Dust layer covers tiny lights": 'local MIXED_KINDS = { "Orb"' in renderer and '"Speck" }' not in renderer.split("local MIXED_KINDS")[1].split("\n")[0],
    "Gloss has bounded haze and dust layers": 'MAX_ORBS, MAX_DUST, MAX_HAZE = 32, 40, 6' in renderer and 'local function paintDust' in renderer and 'local function paintHaze' in renderer,
    "Mood palettes cover ocean, neon, nebula, mint, night and rain": all(f"{m} = {{" in renderer for m in ["Ocean", "Neon", "Nebula", "Mint", "Night", "Rain"]),
    "ThemeStore persists Shape, Mood, Haze and Dust within ranges": 'Shape = { 1, 7 }' in store and 'Mood = { 1, 7 }' in store and 'Haze = { 0, 1 }' in store and 'Dust = { 0, 40 }' in store and 'Shape = 1, Mood = 1, Haze = 0.55, Dust = 22' in store,
    "ThemeStore rounds choice-style settings to whole indexes": 'BACKGROUND_INTEGER_FIELDS' in store and 'Gloss = { Shape = true, Mood = true, Dust = true }' in store,
    "Theme Editor offers Shape and Mood pickers for Gloss": 'CHOICE_FIELDS' in editor and '"Hexagon"' in editor and '"Nebula"' in editor and 'FIELD_PRIORITY' in editor,
    "Gloss degrades dust and haze with the quality governor": 'qualityDustLimit' in renderer,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + "  " + name)
print(f"Gloss static integration checks: {len(checks)-len(failed)}/{len(checks)} passed")
raise SystemExit(1 if failed else 0)
