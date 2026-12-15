-- Features/Universal/Keybinds: persistent keyboard dispatcher and independently floating touch buttons.
-- Legacy FlightKeybind remains supported; button UI is outside renderer scopes and survives renderer changes.
local ctx = ...
local Scope = ctx.Require("Core/Lifecycle").Scope
local Components = ctx.Require("UI/Components")
local KeybindConfig = ctx.Require("Core/KeybindConfig")

local function bindingKeyValid(name)
	return KeybindConfig.ValidId(name)
end

local function keyCodeFor(name)
	if type(name) ~= "string" or name == "" or name == "None" then return nil end
	local ok, value = pcall(function() return Enum.KeyCode[name] end)
	if ok and value and value ~= Enum.KeyCode.Unknown then return value end
	return nil
end

local function notify(jk, title, message, level)
	if jk.UI and jk.UI.Notify then pcall(function() jk.UI:Notify(title, message, level or "Info", 4) end) end
end

local function runBinding(jk, binding)
	local action, target = binding.Action, tostring(binding.Target or "")
	if action == "ToggleFeature" then
		local info = jk.Modules:Describe(target)
		if not info then return false, "Unknown feature: " .. target end
		if info.Availability ~= "Available" then return false, target .. " is unavailable: " .. tostring(info.Reason or info.Availability) end
		if info.UI and info.UI.StatePath and info.UI.Control ~= "Toggle" then return false, target .. " is value-driven; use SetValue for its numeric control." end
		local ok, reason = jk.Modules:SetEnabled(target, not info.Enabled)
		return ok, ok and (target .. (not info.Enabled and " enabled." or " disabled.")) or tostring(reason)
	elseif action == "SetValue" then
		local info = jk.Modules:Describe(target)
		if not info then return false, "Unknown feature: " .. target end
		local ui, path = info.UI or {}, (info.UI or {}).StatePath
		if type(path) ~= "string" or path == "" then return false, target .. " does not expose a configurable value." end
		local value = tonumber(binding.Value)
		if not value or value ~= value or value < -100000 or value > 100000 then return false, "SetValue requires a finite numeric value." end
		if ui.Minimum ~= nil and value < ui.Minimum then return false, "Value is below the allowed minimum (" .. tostring(ui.Minimum) .. ")." end
		if ui.Maximum ~= nil and value > ui.Maximum then return false, "Value is above the allowed maximum (" .. tostring(ui.Maximum) .. ")." end
		jk.State:Set(path, value)
		return true, target .. " value set to " .. tostring(value) .. "."
	elseif action == "ExecuteCommand" then
		if not jk.Admin or type(jk.Admin.Execute) ~= "function" then return false, "Admin command engine is unavailable." end
		if target == "" then return false, "Command text is empty." end
		local normalized = type(jk.Admin.Normalize) == "function" and jk.Admin:Normalize(target) or target
		local result = jk.Admin:Execute(normalized)
		return result and result.Ok ~= false, result and tostring(result.Message or result.Code or "Command executed.") or "Command executed."
	elseif action == "UIToggle" then if not jk.UI then return false, "UI controller unavailable." end; jk.UI:Toggle(); return true, "Menu visibility toggled."
	elseif action == "UIOpen" then if not jk.UI then return false, "UI controller unavailable." end; jk.UI:Show(); return true, "Menu opened."
	elseif action == "UIHide" then if not jk.UI then return false, "UI controller unavailable." end; jk.UI:Hide(); return true, "Menu hidden."
	elseif action == "UIMinimize" then
		if not jk.UI or type(jk.UI.Minimize) ~= "function" then return false, "Minimize is unavailable in the current UI style." end
		jk.UI:Minimize(); return true, "Minimize action requested."
	end
	return false, "Unknown keybind action: " .. tostring(action)
end

local function labelFor(binding, info)
	local label = type(binding.Label) == "string" and binding.Label:match("^%s*(.-)%s*$") or ""
	if label == "" then label = tostring((binding.Target and binding.Target ~= "") and binding.Target or binding.Action or "Keybind") end
	if binding.Action == "ToggleFeature" and info then label ..= info.Enabled and "  · ON" or "  · OFF" end
	return label
end

local function positionOf(binding, order)
	local p = binding.Position
	if type(p) == "table" and type(p.XScale) == "number" and type(p.XOffset) == "number" and type(p.YScale) == "number" and type(p.YOffset) == "number" then
		return UDim2.new(math.clamp(p.XScale, 0, 1), math.clamp(p.XOffset, -500, 500), math.clamp(p.YScale, 0, 1), math.clamp(p.YOffset, -500, 500))
	end
	local index = math.max(0, order - 1)
	local column, row = math.floor(index / 8), index % 8
	return UDim2.new(1, -146 - column * 142, 0.14 + row * 0.095, 0)
end

return {
	{
		Name = "FlightKeybind", Description = "Legacy optional hotkey to toggle Flight. Advanced bindings are configured in Settings.",
		Category = "Keybinds", Type = "Feature", DefaultState = true, AlwaysActive = true,
		UI = { Control = "Keybind", StatePath = "settings.keybinds.flight", Value = "None", Width = 96 },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local input, changedAt = jk.Services.UserInputService, 0
			if not input then error("UserInputService unavailable", 0) end
			scope:OnCleanup(jk.State:Subscribe("settings.keybinds.flight", function() changedAt = os.clock() end))
			local function handleLegacy(io, advanced)
				if type(advanced) == "table" then for _, b in pairs(advanced) do if type(b) == "table" and b.Key == io.KeyCode.Name then return end end end
				if os.clock() - changedAt < 0.35 or keyCodeFor(jk.State:Get("settings.keybinds.flight")) ~= io.KeyCode then return end
				local flight = jk.Modules:Describe("Flight")
				if not flight or flight.Availability ~= "Available" then notify(jk, "Flight hotkey", "Flight is unavailable in this environment.", "Warning"); return end
				local ok, reason = jk.Modules:SetEnabled("Flight", not flight.Enabled)
				if not ok then jk.Log:Warn("Keybinds", "Flight hotkey failed: %s", tostring(reason)) end
			end

			-- Floating controls are owned by this always-active module, never by any renderer.
			local gui, buttons, order = nil, {}, 0
			local function removeFloating(id)
				local entry = buttons[id]
				if not entry then return end
				for _, connection in ipairs(entry.Connections or {}) do pcall(function() connection:Disconnect() end) end
				if entry.Root then entry.Root:Destroy() end
				buttons[id] = nil
			end
			local renderCap = jk.Capabilities and jk.Capabilities:Get("Rendering")
			local okParent, container = false, nil
			if renderCap then okParent, container = renderCap:Invoke("GetGuiParent") end
			if okParent and container then
				gui = Instance.new("ScreenGui"); gui.Name = "JkrouztKeybindButtons"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true; gui.DisplayOrder = 142; gui.Parent = container
				scope:OnCleanup(function() for id in pairs(buttons) do removeFloating(id) end; if gui then gui:Destroy(); gui = nil end end)
			end

			local function refreshButton(id, record)
				local entry = buttons[id]
				if type(record) ~= "table" or record.ButtonVisible == false or not gui then
					if entry then removeFloating(id) end
					return
				end
				if not entry then
					order += 1
					local root = Components.New("TextButton", { Name = "Keybind_" .. tostring(id), Text = "", AutoButtonColor = true, Size = UDim2.fromOffset(134, 38), Position = positionOf(record, order), BackgroundColor3 = Components.Theme.Accent, TextColor3 = Components.Theme.Text, BorderSizePixel = 0, Active = true, Selectable = true, ZIndex = 142, Parent = gui }, { Components.Corner(8), Components.Stroke(Components.Theme.Border, 0.3, 1) })
					local caption = Components.Label({ Name = "Caption", Parent = root, Text = "", Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0), TextColor3 = Components.Theme.Text, TextSize = 10, TextTruncate = Enum.TextTruncate.AtEnd, Active = false, ZIndex = 143 })
					local dragInput, dragging, startPosition, moved, suppressActivation = nil, false, nil, false, false
					local connections = {}
					local function clampPosition()
						if not root.Parent then return end
						local camera = jk.Services.Workspace.CurrentCamera
						local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)
						local pos = root.Position
						local x = math.clamp(pos.X.Scale * viewport.X + pos.X.Offset, 0, math.max(0, viewport.X - root.AbsoluteSize.X))
						local y = math.clamp(pos.Y.Scale * viewport.Y + pos.Y.Offset, 0, math.max(0, viewport.Y - root.AbsoluteSize.Y))
						root.Position = UDim2.fromOffset(x, y)
					end
					connections[#connections + 1] = root.InputBegan:Connect(function(io)
						if Components.IsPointerPress(io) then dragging, dragInput, startPosition, moved = true, io, root.Position, false end
					end)
					connections[#connections + 1] = jk.Services.UserInputService.InputChanged:Connect(function(io)
						if not dragging or not Components.IsDragMove(dragInput, io) then return end
						local delta = io.Position - dragInput.Position
					if math.abs(delta.X) + math.abs(delta.Y) > 5 then moved = true end
					root.Position = startPosition + UDim2.fromOffset(delta.X, delta.Y)
					end)
					connections[#connections + 1] = jk.Services.UserInputService.InputEnded:Connect(function(io)
						if dragging and Components.IsDragEnd(dragInput, io) then
							dragging, dragInput = false, nil
							if moved then suppressActivation = true; task.defer(function() suppressActivation = false end) end
							clampPosition()
							local pos = root.Position
						jk.State:Set("settings.keybinds.bindings." .. tostring(id) .. ".Position", { XScale = pos.X.Scale, XOffset = pos.X.Offset, YScale = pos.Y.Scale, YOffset = pos.Y.Offset })
						end
					end)
					connections[#connections + 1] = root.Activated:Connect(function()
						if suppressActivation then suppressActivation = false; return end
						local current = jk.State:Get("settings.keybinds.bindings." .. tostring(id))
						if type(current) ~= "table" or current.ButtonEnabled == false then return end
						local ok, success, detail = pcall(runBinding, jk, current)
						if ok then notify(jk, "Keybind button", tostring(detail), success and "Info" or "Warning") else jk.Log:Warn("Keybinds", "button %s failed: %s", tostring(id), tostring(success)); notify(jk, "Keybind error", "The keybind action failed.", "Warning") end
					end)
					entry = { Root = root, Caption = caption, Connections = connections }; buttons[id] = entry
					task.defer(clampPosition)
				end
				local info = record.Action == "ToggleFeature" and jk.Modules:Describe(tostring(record.Target or "")) or nil
				entry.Caption.Text = labelFor(record, info)
				local activeTheme = jk.UI and type(jk.UI.GetTheme) == "function" and jk.UI:GetTheme() or Components.Theme
				entry.Root.BackgroundColor3 = activeTheme.Accent or Components.Theme.Accent
				entry.Caption.TextColor3 = activeTheme.Text or Components.Theme.Text
				entry.Root.Visible = true
				entry.Root.Active = record.ButtonEnabled ~= false
				entry.Root.BackgroundTransparency = entry.Root.Active and 0.08 or 0.6
				if not record.Position then entry.Root.Position = positionOf(record, order) end
			end
			local function refreshAll(bindings)
				bindings = type(bindings) == "table" and bindings or {}
				for id in pairs(buttons) do if bindings[id] == nil then removeFloating(id) end end
				for id, record in pairs(bindings) do if bindingKeyValid(id) then refreshButton(id, record) end end
			end
			scope:OnCleanup(jk.State:Subscribe("settings.keybinds.bindings", refreshAll, { Immediate = true }))
			scope:OnCleanup(jk.State:Subscribe("modules", function() refreshAll(jk.State:Get("settings.keybinds.bindings")) end))
			scope:OnCleanup(jk.State:Subscribe("runtime.themeRevision", function() refreshAll(jk.State:Get("settings.keybinds.bindings")) end))

			scope:Connect(input.InputBegan, function(io, processed)
				if jk.KeybindCaptureActive or processed or input:GetFocusedTextBox() then return end
				if io.UserInputType ~= Enum.UserInputType.Keyboard or io.KeyCode == Enum.KeyCode.Unknown then return end
				local bindings = jk.State:Get("settings.keybinds.bindings")
				handleLegacy(io, bindings)
				if type(bindings) ~= "table" then return end
				KeybindConfig.Dispatch(bindings, io.KeyCode, keyCodeFor, function(id,binding)
					local ok, succeeded, detail = pcall(runBinding, jk, binding)
					if not ok then jk.Log:Warn("Keybinds", "binding %s failed: %s", id, tostring(succeeded)); notify(jk, "Keybind error", "A keybind failed. Check diagnostics.", "Warning")
					else notify(jk, "Keybind", tostring(detail), succeeded and "Info" or "Warning") end
				end, jk.KeybindCaptureActive or processed or input:GetFocusedTextBox() ~= nil)
			end)
		end,
	},
}
