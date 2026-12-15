-- Games/1318971886: Break In (Story), universe ID verified against the Roblox listing.
-- Two mapped places: the lobby (role registration) and the story gameplay place (tools, teleports, player, world).
local ctx = ...
local LOBBY_PLACE_ID = 3851622790
local GAME_PLACE_ID = 4620170611

local function load(paths)
    local modules, errors = {}, {}
    for _, path in ipairs(paths) do
        local ok, defs = ctx.TryRequire(path)
        if ok and type(defs) == "table" then
            for _, def in ipairs(defs) do modules[#modules + 1] = def end
        else
            errors[#errors + 1] = path .. " failed to load: " .. tostring(defs)
        end
    end
    return modules, errors
end

if game.PlaceId == LOBBY_PLACE_ID then
    local modules, errors = load({ "Features/BreakIn/Lobby" })
    return { Name = "Break In (Story) — Lobby", Modules = modules, LoadErrors = errors }
end
if game.PlaceId == GAME_PLACE_ID then
    local modules, errors = load({ "Features/BreakIn/Gameplay", "Features/BreakIn/World" })
    return { Name = "Break In (Story)", Modules = modules, LoadErrors = errors }
end
return {
    Name = "Break In (Story) — Unsupported Place", Modules = {},
    LoadErrors = { "PlaceId " .. tostring(game.PlaceId) .. " has no mapped Break In module (lobby " .. LOBBY_PLACE_ID .. ", gameplay " .. GAME_PLACE_ID .. ")." },
}
