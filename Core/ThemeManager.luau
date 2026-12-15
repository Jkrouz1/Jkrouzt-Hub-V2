-- Core/ThemeManager: semantic theme overlays shared by Modern, Classic, and Mobile.
local ThemeManager = {}
local bases = setmetatable({}, { __mode = "k" })
local function color(hex)
    hex = hex:gsub("#", "")
    return Color3.fromRGB(tonumber(hex:sub(1,2),16), tonumber(hex:sub(3,4),16), tonumber(hex:sub(5,6),16))
end
local palettes = {
    Default = nil,
    Red = { Background="#1E1E27", Surface="#1E1E27", Surface2="#28242A", Surface3="#302B32", Surface4="#3A343C", Border="#51434A", BorderSoft="#40363D", Text="#E2E2E2", Muted="#B8B4B8", Faint="#827B83", Accent="#DF0139", AccentStrong="#C90032", AccentSoft="#7C1230", AccentWash="#471526", White="#FFFFFF" },
    Purple = { Background="#1E202C", Surface="#1E202C", Surface2="#31323E", Surface3="#393A49", Surface4="#454657", Border="#55566B", BorderSoft="#414252", Text="#BFC0D1", Muted="#A2A3B5", Faint="#77788B", Accent="#60519B", AccentStrong="#7565B5", AccentSoft="#55478D", AccentWash="#302A4C", White="#FFFFFF" },
    Gold = { Background="#19171B", Surface="#19171B", Surface2="#252628", Surface3="#303033", Surface4="#3D3B3D", Border="#5B5140", BorderSoft="#403A32", Text="#F0E8D6", Muted="#B6AC99", Faint="#827967", Accent="#D29F22", AccentStrong="#E3B73B", AccentSoft="#896A20", AccentWash="#40331A", Danger="#E67B78", White="#FFFFFF" },
    Yellow = { Background="#192230", Surface="#192230", Surface2="#2C2F38", Surface3="#3D474E", Surface4="#4A555D", Border="#58616A", BorderSoft="#3F4852", Text="#F2F3F5", Muted="#B8C0C7", Faint="#87929C", Accent="#FFCD00", AccentStrong="#E9B900", AccentSoft="#8F791F", AccentWash="#443B1B", White="#FFFFFF" },
    Green = { Background="#272C1A", Surface="#272C1A", Surface2="#446158", Surface3="#354B43", Surface4="#49665B", Border="#5B776B", BorderSoft="#3E564B", Text="#FFFEFF", Muted="#C3D0C9", Faint="#8FA79A", Accent="#9FD700", AccentStrong="#8AC000", AccentSoft="#54791A", AccentWash="#35451C", White="#FFFFFF" },
    Pink = { Background="#241A22", Surface="#241A22", Surface2="#372D36", Surface3="#443640", Surface4="#55434E", Border="#705562", BorderSoft="#4B3B46", Text="#FDD6DD", Muted="#D7B4C0", Faint="#A58592", Accent="#E5A9BF", AccentStrong="#F0BDD0", AccentSoft="#87586D", AccentWash="#49303D", White="#FFFFFF" },
    White = { Background="#FCFBF8", Surface="#FCFBF8", Surface2="#E7E6E4", Surface3="#DEDDDA", Surface4="#D1D0CC", Border="#B6B2AA", BorderSoft="#D0CEC8", Text="#282828", Muted="#5D5B58", Faint="#77736D", Accent="#C79A42", AccentStrong="#B48732", AccentSoft="#E2C58A", AccentWash="#F2E8D4", White="#FFFFFF", Danger="#B82E36", Success="#247A4B", Warning="#9C6B11" },
    Noir = { Background="#232526", Surface="#232526", Surface2="#303234", Surface3="#383A3C", Surface4="#414345", Border="#5A5D60", BorderSoft="#494C4F", Text="#E5E5E5", Muted="#B3B5B6", Faint="#85888A", Accent="#A8AAAC", AccentStrong="#C0C2C4", AccentSoft="#696C6E", AccentWash="#343638", White="#FFFFFF" },
}
-- Surface hierarchy (Background < Surface < Surface2 < Surface3 < Surface4 for dark themes, mirrored for light).
-- Authored palettes keep their hue, accent and text; this pass only guarantees that each elevation level is
-- distinguishable from the one below it (Background used to equal Surface, and Green's ladder was inverted).
local LADDER_GAP = 5        -- minimum luminance step (0-255 scale) between neighbouring levels
local BACKDROP_DARKEN = 0.32 -- dark themes: window backdrop derived from Surface
local BACKDROP_LIGHT = 0.045 -- light themes: backdrop slightly deeper than Surface
local function luminance(c) return (0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B) * 255 end
local function normalizeLadder(p)
    if not (p.Background and p.Surface and p.Surface2 and p.Surface3 and p.Surface4) then return end
    local light = luminance(p.Surface) > 128
    local black, white = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
    -- Elevated levels must be ordered; sort them so an authored outlier cannot invert the ladder.
    local levels = { p.Surface2, p.Surface3, p.Surface4 }
    table.sort(levels, function(a, b)
        if light then return luminance(a) > luminance(b) end
        return luminance(a) < luminance(b)
    end)
    if math.abs(luminance(p.Background) - luminance(p.Surface)) < LADDER_GAP then
        p.Background = p.Surface:Lerp(black, light and BACKDROP_LIGHT or BACKDROP_DARKEN)
    end
    local previous = p.Surface
    for index = 1, 3 do
        local current = levels[index]
        local guard = 0
        while guard < 24 and ((light and luminance(current) > luminance(previous) - LADDER_GAP)
            or (not light and luminance(current) < luminance(previous) + LADDER_GAP)) do
            current = current:Lerp(light and black or white, 0.04)
            guard = guard + 1
        end
        levels[index] = current
        previous = current
    end
    p.Surface2, p.Surface3, p.Surface4 = levels[1], levels[2], levels[3]
end

-- Hex mirror of Components.DefaultTheme, used only as the base for custom themes "started from Default" and as the
-- fallback for tokens a built-in palette does not define. the palette fallback remains centralized in this module.
local defaultPalette = { Background="#090A0D", Surface="#111317", Surface2="#15181D", Surface3="#1B1F25", Surface4="#22272F", Border="#424854", BorderSoft="#343A45", Focus="#749FFF", Divider="#343A45", Text="#F3F5F9", Muted="#9EA5B2", Faint="#646C79", Accent="#749FFF", AccentStrong="#5F8BF0", AccentSoft="#465F99", AccentWash="#222D45", Success="#68D896", Danger="#EE7176", Warning="#ECBF6D", Info="#73C7FF", White="#FFFFFF" }
palettes.Default = defaultPalette
local function toHex(c)
    return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
function ThemeManager.List() return {"Default", "Red", "Purple", "Gold", "Yellow", "Green", "Pink", "White", "Noir"} end
-- Hex palette exactly as the built-in theme renders (elevation ladder applied), for the custom theme editor.
-- Returns nil for an unknown name.
function ThemeManager.Palette(name)
    local source = name == "Default" and defaultPalette or palettes[name]
    if not source then return nil end
    local resolved = {}
    for k, v in pairs(source) do resolved[k] = color(v) end
    if name ~= "Default" then normalizeLadder(resolved) end
    local out = {}
    for k, c in pairs(resolved) do out[k] = toHex(c) end
    for k, v in pairs(defaultPalette) do if out[k] == nil then out[k] = v end end
    return out
end
-- custom: optional hex map from Core/ThemeStore. When given it replaces the named palette and the ladder pass is skipped,
-- so a user's explicit colors are never rewritten.
function ThemeManager.Apply(theme, name, custom, backgroundAnimation)
    if type(theme) ~= "table" then return end
    if not bases[theme] then local base = {}; for k,v in pairs(theme) do base[k]=v end; bases[theme]=base end
    for k,v in pairs(bases[theme]) do theme[k]=v end
    for k in pairs(theme) do if bases[theme][k] ~= nil then else theme[k]=nil end end

    if type(custom) == "table" then
        for k, hex in pairs(custom) do
            if type(k) == "string" and type(hex) == "string" then
                local okColor, value = pcall(color, hex)
                if okColor and typeof(value) == "Color3" then theme[k] = value end
            end
        end
        theme.ThemeName = "Custom"
    else
        local palette = palettes[name] or defaultPalette
        local resolved = {}
        for k,v in pairs(palette) do
            local okColor, value = pcall(color, v)
            if okColor and typeof(value) == "Color3" then resolved[k]=value end
        end
        if name ~= "Default" then normalizeLadder(resolved) end
        for k,v in pairs(resolved) do theme[k]=v end
        theme.ThemeName = palettes[name] and name or "Default"
    end

    -- Every semantic token must remain a Color3 even if a renderer palette or custom record is incomplete.
    for k, hex in pairs(defaultPalette) do
        if typeof(theme[k]) ~= "Color3" then theme[k] = color(hex) end
    end
    -- Animation configuration is independent of the semantic Background Color3 token.
    theme.BackgroundAnimation = type(backgroundAnimation) == "table" and backgroundAnimation or nil
end
return ThemeManager
