-- Games/905198065: Blocks n' Props.
local ctx = ...
if game.PlaceId ~= 2537430692 then
    return { Name = "Blocks n' Props — Unsupported Place", Modules = {}, LoadErrors = { "The supplied reference is mapped to PlaceId 2537430692." } }
end
local ok, modules = ctx.TryRequire("Features/BlocksNProps/Gameplay")
return { Name = "Blocks n' Props", Modules = ok and modules or {}, LoadErrors = ok and {} or { "Features/BlocksNProps/Gameplay failed to load: " .. tostring(modules) } }
