-- Games/210851291: Build A Boat For Treasure experience pack.
local ctx = ...
local modules, loadErrors = {}, {}
for _, path in ipairs({ "Features/BABFT/Gameplay" }) do
    local ok, defs = ctx.TryRequire(path)
    if ok and type(defs) == "table" then
        for _, def in ipairs(defs) do modules[#modules + 1] = def end
    else
        loadErrors[#loadErrors + 1] = path .. " failed to load: " .. tostring(defs)
    end
end
return { Name = "Build A Boat For Treasure", Modules = modules, LoadErrors = loadErrors }
