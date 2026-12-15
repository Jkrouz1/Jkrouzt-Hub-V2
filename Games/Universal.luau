-- Games/Universal: content pack that works in every experience. Depends on the public runtime API only.
-- Experience-specific packs live in Games/<GameId>.luau with the same shape.
local ctx = ...

local modules = {}
local loadErrors = {} -- reported through the runtime logger by Core/Bootstrap
for _, path in ipairs({
	"Features/Universal/Character",
	"Features/Universal/Utility",
	"Features/Universal/Comfort",
	"Features/Universal/Visual",
	"Features/Universal/Aimbot",
	"Features/Universal/SharedReach",
	"Features/Universal/ToolUtilities",
	"Features/Universal/Server",
	"Features/Universal/Spectate",
	"Features/Universal/Console",
	"Features/Universal/Lab",
	"Features/Universal/ControlGallery",
	"Features/Universal/Keybinds",
}) do
	local ok, list = ctx.TryRequire(path) -- one broken file must not remove the rest of the pack
	if ok and type(list) == "table" then
		for _, def in ipairs(list) do
			modules[#modules + 1] = def
		end
	else
		loadErrors[#loadErrors + 1] = path .. " failed to load: " .. tostring(list)
	end
end

modules[#modules + 1] = {
	Name = "Diagnostics",
	Description = "Reports detected executor capabilities",
	Category = "System",
	Type = "Feature",
	DefaultState = false,
	UI = { Control = "Toggle" },
	Start = function(env)
		local jk = env.Jkrouzt
		local available = {}
		for _, entry in ipairs(jk.Capabilities:Report()) do
			available[#available + 1] = entry.Name .. (entry.Available and "=yes" or "=no")
		end
		local summary = table.concat(available, "  ")
		env.Log:Info("capabilities: %s", summary)
		if jk.UI then
			jk.UI:Notify("Diagnostics", summary, "Info", 8)
		end
	end,
}

return { Name = "Universal", Modules = modules, LoadErrors = loadErrors }
