-- Games/66654135: focused MM2 pack. Only the expanded MM2 feature set and
-- the retained MM2PerformanceMode are active; universal expansions live in Games/Universal.
local ctx = ...
local modules, loadErrors = {}, {}
for _, path in ipairs({ "Features/MM2/Quality", "Features/MM2/ExpandedFeatures", "Features/MM2/Combat" }) do
    local ok, definitions = ctx.TryRequire(path)
    if ok and type(definitions) == "table" then
        for _, def in ipairs(definitions) do modules[#modules + 1] = def end
    else
        loadErrors[#loadErrors + 1] = path .. " failed to load: " .. tostring(definitions)
    end
end
return { Name = "Murder Mystery 2", Modules = modules, LoadErrors = loadErrors }
