-- UI/IconRegistry: semantic feature-to-icon mapping shared by every renderer.
local Registry = {}
local EXACT = {
    Flight = "wing", JkrouztFlight = "wing", FlightSpeed = "wind",
    TeleportToPlayer = "teleport", MM2MapTeleport = "teleport", MM2LobbyTeleport = "teleport",
    Spectate = "eye", SpectatePrev = "chevron-left", SpectateNext = "chevron-right",
    WalkSpeed = "gauge", JumpPower = "move", InfiniteJump = "move", Noclip = "move",
    AntiFling = "shield-alert", AntiVoid = "shield-off", Invisible = "eye-off", TouchFling = "move", FlingAll = "users",
    ESP = "eye", JkrouztESP = "eye", XRay = "scan", Fullbright = "sun",
    Rejoin = "refresh", ServerHop = "globe", CopyJobId = "copy", AntiIdle = "clock",
    FpsLimiter = "dashboard", PerformanceAlerts = "activity", SessionTimer = "clock", PerfReadout = "chart", FieldOfView = "crosshair",
    BrookhavenLandmarks = "map-pin", BrookhavenHouseNavigation = "home", BrookhavenHouseInteractions = "home",
    BrookhavenNameRGB = "edit", BrookhavenBioRGB = "message-circle",
    BrookhavenPropCandidateScan = "search", MM2PerformanceMode = "cpu", JkrouztMM2RoleESP = "users", MM2RolePlayerESP = "user",
    GunMarkers = "target", MM2GunESP = "target", MM2GunGrab = "move", MM2CoinsESP = "coins",
    MM2CoinsSafeFarm = "route", MM2KillAura = "zap", MM2SilentAim = "crosshair", MM2KillAll = "users", MM2ShootMurderer = "target",
    JkrouztConsole = "terminal-square", ConsoleLogger = "clipboard", ConsoleView = "terminal",
    ConsoleCopy = "copy", ConsoleDiagnose = "activity", ConsoleClear = "trash", Diagnostics = "activity",
    Admin = "shield-check", FlightKeybind = "keyboard",
}
local CATEGORY = {
    Home = "home", ["Supported Games"] = "gamepad", Character = "user", Utility = "toolbox", Visual = "eye", Server = "server",
    Workspace = "puzzle", Tools = "toolbox", Camera = "camera", Vehicle = "cart", Diagnostics = "activity", Players = "users",
    System = "command", Settings = "settings", Controls = "sliders", ["Controls Lab"] = "sliders",
    Keybinds = "keyboard",
    -- Every supported experience section uses one consistent gamepad indicator.
    Brookhaven = "gamepad", MM2 = "gamepad", ["The Intruder"] = "gamepad",
    ["Break In"] = "gamepad", ["Break In 2"] = "gamepad", ["Blocks n' Props"] = "gamepad",
    ["Build A Boat For Treasure"] = "gamepad",
    ["Hide and Seek Extreme"] = "gamepad", SATKIA = "gamepad",
    ["Survive and Kill the Killers in Area 51"] = "gamepad",
    Combat = "target", Movement = "move",
}
local RULES = {
    {"teleport", "teleport"}, {"spectateprev", "chevron-left"}, {"spectatenext", "chevron-right"},
    {"spectate", "eye"}, {"flight", "wing"}, {"fly", "wing"}, {"jump", "move"}, {"walkspeed", "gauge"},
    {"noclip", "move"}, {"antifling", "shield-alert"}, {"antivoid", "shield-off"}, {"invisible", "eye-off"},
    {"fling", "move"}, {"esp", "eye"}, {"xray", "scan"}, {"bright", "sun"}, {"fov", "crosshair"},
    {"timer", "clock"}, {"perf", "chart"}, {"fps", "gauge"}, {"coin", "coins"}, {"gun", "target"},
    {"role", "users"}, {"murderer", "target"}, {"kill", "zap"}, {"serverhop", "globe"}, {"rejoin", "refresh"},
    {"copy", "copy"}, {"console", "terminal-square"}, {"admin", "shield-check"}, {"setting", "settings"},
    {"debug", "bug"}, {"lab", "toolbox"}, {"keybind", "keyboard"}, {"speed", "gauge"},
}
function Registry.ForFeature(name, category)
    name = tostring(name or "")
    if EXACT[name] then return EXACT[name] end
    local lower = string.lower(name)
    for _, rule in ipairs(RULES) do if string.find(lower, rule[1], 1, true) then return rule[2] end end
    return CATEGORY[category] or CATEGORY[name] or "puzzle"
end
function Registry.ForCategory(category) return CATEGORY[category] or "grid" end

function Registry.ForGame(universeId)
    local games = {
        [66654135] = { Symbol = "🔪", Name = "Murder Mystery 2" },
        [3109731140] = { Symbol = "🚪", Name = "The Intruder" },
        [1318971886] = { Symbol = "🎭", Name = "Break In" },
        [4807308814] = { Symbol = "🏠", Name = "Break In 2" },
        [1686885941] = { Symbol = "⌂", Name = "Brookhaven" },
        [905198065] = { Symbol = "▦", Name = "Blocks n' Props" },
        [210851291] = { Symbol = "⛵", Name = "Build A Boat For Treasure" },
        [93740418] = { Symbol = "🔎", Name = "Hide and Seek Extreme" },
        [73754455] = { Symbol = "☠", Name = "Survive and Kill the Killers in Area 51" },
    }
    return games[tonumber(universeId)] or { Symbol = "🎮", Name = "Universal" }
end
-- One white-on-transparent PNG per icon; the color comes from Registry.Tint (ImageColor3), so icons follow every built-in and
-- custom theme and stay visible on light and dark surfaces. The `selected` argument is kept for API compatibility only: the
-- baked "-blue" variants are no longer requested because they ignore the theme.
function Registry.Path(name, selected) return "Icons/PNG/" .. tostring(name) .. ".png" end
-- Icon color for a state: active/selected -> theme accent, idle -> secondary text. Falls back safely for partial themes.
function Registry.Tint(theme, active)
    theme = theme or {}
    if active then return theme.Accent or theme.Text end
    return theme.Muted or theme.Text
end
return Registry
