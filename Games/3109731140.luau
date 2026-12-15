-- Games/3109731140: The Intruder.
-- Detection is by UniverseId, never by PlaceId: the experience spans several places and every one of them keeps the
-- full feature set. Place-specific values are awaited by the modules themselves (see Features/TheIntruder/Gameplay).
local ctx = ...
local UNIVERSE_ID = 3109731140
local universe = tonumber(game.GameId)
if universe ~= UNIVERSE_ID then
    return { Name = "The Intruder — Unsupported Universe", Modules = {}, LoadErrors = { "UniverseId " .. tostring(universe) .. " is not The Intruder (" .. UNIVERSE_ID .. ")." } }
end
local ok, modules = ctx.TryRequire("Features/TheIntruder/Gameplay")
return { Name = "The Intruder", Modules = ok and modules or {}, LoadErrors = ok and {} or { "Features/TheIntruder/Gameplay failed to load: " .. tostring(modules) } }
