-- Games/1686885941: Brookhaven experience pack.
-- Each module is isolated so one unavailable feature does not block the remaining pack.
local ctx = ...
local modules, loadErrors = {}, {}
for _, path in ipairs({
    "Features/Brookhaven/Landmarks",
    "Features/Brookhaven/House",
    "Features/Brookhaven/Identity",
    "Features/Brookhaven/Props",
    "Features/Brookhaven/CouchTool",
    "Features/Brookhaven/SeatCatch",
}) do
    local ok, definitions = ctx.TryRequire(path)
    if ok and type(definitions) == "table" then
        for _, def in ipairs(definitions) do modules[#modules + 1] = def end
    else
        loadErrors[#loadErrors + 1] = path .. " failed to load: " .. tostring(definitions)
    end
end
return { Name = "Brookhaven", Modules = modules, LoadErrors = loadErrors }
