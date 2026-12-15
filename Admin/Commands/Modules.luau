-- Admin/Commands/Modules: commands for inspecting and managing registered Jkrouzt modules.
-- These commands only call the existing module registry; they do not duplicate lifecycle logic.
local function resolveModule(runtime, query)
	if not runtime or not runtime.Modules then return nil, "module registry is unavailable" end
	if type(query) ~= "string" or query == "" then return nil, "provide a module name" end
	local needle = query:lower()
	for _, info in ipairs(runtime.Modules:List()) do
		if info.Name:lower() == needle then return info end
	end
	return nil, "no module named '" .. query .. "'"
end

local function formatModule(info)
	local state = info.Enabled and "enabled" or "disabled"
	local status = tostring(info.Status or "Unknown")
	local availability = tostring(info.Availability or "Unknown")
	local message = info.Name .. " — " .. state .. " / " .. status .. " / " .. availability
	if info.Description and info.Description ~= "" then message ..= "\n" .. info.Description end
	if info.Reason and info.Reason ~= "" then message ..= "\nReason: " .. info.Reason end
	return message
end

local function definitions()
	return {
		{
			Name = "features", Aliases = { "modules" }, Category = "Modules",
			Description = "List registered user-facing modules, optionally filtered by name or category.",
			Arguments = { { Name = "filter", Type = "string", Required = false } },
			Execute = function(context, args)
				local runtime = context.Runtime
				if not runtime or not runtime.Modules then return context.Result.Error("Module registry is unavailable.", "MODULES_UNAVAILABLE") end
				local query = args[1] and args[1]:lower() or nil
				local items, lines = {}, { "Registered modules:" }
				for _, info in ipairs(runtime.Modules:List()) do
					if not query or info.Name:lower():find(query, 1, true) or tostring(info.Category):lower():find(query, 1, true) then
						items[#items + 1] = info
						lines[#lines + 1] = string.format("%s — %s [%s]", info.Name, info.Enabled and "ON" or "OFF", info.Availability)
					end
				end
				if #items == 0 then return context.Result.Info("No modules matched" .. (query and (" '" .. query .. "'") or "") .. ".") end
				return context.Result.Info(table.concat(lines, "\n"), { Modules = items })
			end,
		},
		{
			Name = "module", Aliases = { "moduleinfo" }, Category = "Modules",
			Description = "Inspect a registered module's enabled state and availability.",
			Arguments = { { Name = "name", Type = "string", Required = true } },
			Execute = function(context, args)
				local info, reason = resolveModule(context.Runtime, args[1])
				if not info then return context.Result.Error(reason, "MODULE_NOT_FOUND") end
				return context.Result.Info(formatModule(info), { Module = info })
			end,
		},
		{
			Name = "enable", Category = "Modules",
			Description = "Enable an available registered module.",
			Arguments = { { Name = "name", Type = "string", Required = true } },
			Execute = function(context, args)
				local info, reason = resolveModule(context.Runtime, args[1])
				if not info then return context.Result.Error(reason, "MODULE_NOT_FOUND") end
				if info.Name == "Admin" then return context.Result.Error("Admin is a protected core module.", "PROTECTED_MODULE") end
				local ok, setReason = context.Runtime.Modules:Enable(info.Name)
				if not ok then return context.Result.Error("Could not enable " .. info.Name .. ": " .. tostring(setReason), "MODULE_ENABLE_FAILED") end
				local latest = context.Runtime.Modules:Describe(info.Name)
				return context.Result.Success(info.Name .. " enabled.", { Module = latest })
			end,
		},
		{
			Name = "disable", Category = "Modules",
			Description = "Disable a registered module and run its lifecycle cleanup.",
			Arguments = { { Name = "name", Type = "string", Required = true } },
			Execute = function(context, args)
				local info, reason = resolveModule(context.Runtime, args[1])
				if not info then return context.Result.Error(reason, "MODULE_NOT_FOUND") end
				if info.Name == "Admin" then return context.Result.Error("Admin is a protected core module.", "PROTECTED_MODULE") end
				local ok, setReason = context.Runtime.Modules:Disable(info.Name)
				if not ok then return context.Result.Error("Could not disable " .. info.Name .. ": " .. tostring(setReason), "MODULE_DISABLE_FAILED") end
				local latest = context.Runtime.Modules:Describe(info.Name)
				return context.Result.Success(info.Name .. " disabled.", { Module = latest })
			end,
		},
		{
			Name = "toggle", Category = "Modules",
			Description = "Toggle a registered module's enabled state.",
			Arguments = { { Name = "name", Type = "string", Required = true } },
			Execute = function(context, args)
				local info, reason = resolveModule(context.Runtime, args[1])
				if not info then return context.Result.Error(reason, "MODULE_NOT_FOUND") end
				if info.Name == "Admin" then return context.Result.Error("Admin is a protected core module.", "PROTECTED_MODULE") end
				local nextEnabled = not info.Enabled
				local ok, setReason = context.Runtime.Modules:SetEnabled(info.Name, nextEnabled)
				if not ok then return context.Result.Error("Could not toggle " .. info.Name .. ": " .. tostring(setReason), "MODULE_TOGGLE_FAILED") end
				return context.Result.Success(info.Name .. (nextEnabled and " enabled." or " disabled."), { Module = context.Runtime.Modules:Describe(info.Name) })
			end,
		},
	}
end

return definitions
