-- UI/KeybindPanel: shared advanced shortcut editor mounted on the Keybinds page.
local ctx = ...
local Components = ctx.Require("UI/Components")
local KeybindConfig = ctx.Require("Core/KeybindConfig")
local Panel = {}

local function text(parent, value, size, position, color, fontSize, wrap)
	return Components.Label({ Parent = parent, Text = value, Size = size, Position = position, TextColor3 = color, TextSize = fontSize or 11, TextWrapped = wrap == true, TextYAlignment = Enum.TextYAlignment.Top })
end
local function card(parent, name, height, theme)
	return Components.Card(parent, { Name = name, Size = UDim2.new(1, -4, 0, height), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
end
local function heading(parent, title, description, order)
	local section = Components.Section(parent, { Title = title, Description = description, Size = UDim2.new(1, -4, 0, 42) })
	section.LayoutOrder = order
	return section
end
local function note(parent, title, description, order, theme, height)
	local section = Components.Section(parent, { Title = title, Description = description, Size = UDim2.new(1, -4, 0, height or 72) })
	section.LayoutOrder = order
	return section
end
local function action(parent, scope, name, caption, order, theme, callback)
	local button = Components.Button({ Name = name, Size = UDim2.new(1, -4, 0, 38), Text = caption, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface3 or theme.Surface, CornerRadius = 5, Parent = parent }, callback, scope)
	button.LayoutOrder = order
	return button
end

function Panel.Render(parent, jk, theme, scope)
	local order = 1000
	heading(parent, "ADVANCED KEYBINDS", "Assign keyboard shortcuts to features, numeric controls, Admin commands, and UI actions. Bindings save to settings.json.", order, theme); order += 1
	local bindCard = card(parent, "AdvancedKeybindEditor", 204, theme); bindCard.LayoutOrder = order; order += 1
	local uis = jk.Services and jk.Services.UserInputService
	local selectedAction = "ToggleFeature"
	local capturedKey = nil
	local targetInput = Instance.new("TextBox")
	targetInput.Name = "KeybindTarget"; targetInput.Size = UDim2.new(1,-24,0,28); targetInput.Position = UDim2.fromOffset(12,44)
	targetInput.BackgroundColor3 = theme.Surface or theme.Background; targetInput.TextColor3 = theme.Text; targetInput.PlaceholderColor3 = theme.Muted
	targetInput.PlaceholderText = "Command text (only for ExecuteCommand)"; targetInput.Text = ""; targetInput.TextSize = 10
	targetInput.Font = Components.Font.Regular; targetInput.ClearTextOnFocus = false; targetInput.TextXAlignment = Enum.TextXAlignment.Left
	targetInput.Parent = bindCard; Components.Corner(5).Parent = targetInput; Components.Stroke(theme.Border, 0.55, 1).Parent = targetInput
	local function bindingRow(id, binding, name)
		local row = card(parent, name .. tostring(id), 132, theme)
		row.LayoutOrder = order; order += 1
		local actionName = tostring(binding.Action or "")
		text(row, tostring(binding.Key or "?") .. "  ->  " .. actionName, UDim2.new(1,-16,0,18), UDim2.fromOffset(10,7), theme.Text, 10)
		local detail = tostring(binding.Target or "UI action")
		if actionName == "SetValue" then detail ..= " = " .. tostring(binding.Value or "") end
		text(row, detail, UDim2.new(1,-16,0,18), UDim2.fromOffset(10,27), theme.Muted, 9, true)
		local labelBox = Components.New("TextBox", { Name="ButtonLabel_"..tostring(id), Text=tostring(binding.Label or ""), PlaceholderText="Floating button label (blank uses feature name)", ClearTextOnFocus=false, TextSize=9, TextColor3=theme.Text, PlaceholderColor3=theme.Muted, BackgroundColor3=theme.Surface, BorderSizePixel=0, Size=UDim2.new(1,-82,0,26), Position=UDim2.fromOffset(8,51), Parent=row })
		Components.Corner(5).Parent = labelBox
		local saveLabel = action(row, scope, "SaveLabel_"..tostring(id), "Save label", 1, theme, function()
			jk.State:Set("settings.keybinds.bindings."..tostring(id)..".Label", labelBox.Text)
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "Floating button label saved.", "Success", 3) end
		end)
		saveLabel.Size=UDim2.new(0,68,0,26); saveLabel.Position=UDim2.new(1,-74,0,51)
		local function smallButton(suffix, caption, x, callback)
			local b=action(row,scope,suffix..tostring(id),caption,1,theme,callback)
			b.Size=UDim2.new(0.25,-5,0,27); b.Position=UDim2.new(x,0,0,91); return b
		end
		smallButton("ButtonVisibility_", binding.ButtonVisible == false and "Show" or "Hide", 0, function()
			local current=jk.State:Get("settings.keybinds.bindings."..tostring(id)..".ButtonVisible") ~= false
			jk.State:Set("settings.keybinds.bindings."..tostring(id)..".ButtonVisible", not current)
		end)
		smallButton("ButtonEnabled_", binding.ButtonEnabled == false and "Enable" or "Disable", 0.25, function()
			local current=jk.State:Get("settings.keybinds.bindings."..tostring(id)..".ButtonEnabled") ~= false
			jk.State:Set("settings.keybinds.bindings."..tostring(id)..".ButtonEnabled", not current)
		end)
		smallButton("BindingEnabled_", binding.Enabled == false and "Activate" or "Pause", 0.5, function()
			local current=jk.State:Get("settings.keybinds.bindings."..tostring(id)..".Enabled") ~= false
			jk.State:Set("settings.keybinds.bindings."..tostring(id)..".Enabled", not current)
		end)
		smallButton("Remove_", "Remove", 0.75, function()
			jk.State:Set("settings.keybinds.bindings."..tostring(id), nil)
			if row.Parent then row:Destroy() end
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "Binding and floating button removed.", "Info", 3) end
		end)
		return row
	end
	local featureChoices = {}
	for _, info in ipairs(jk.Modules:List({Type="Feature", IncludeHidden=false})) do
		if info.Name ~= "FlightKeybind" and not (info.UI and info.UI.Control == "Keybind") then
			featureChoices[#featureChoices+1] = {Label=tostring(info.Name) .. "  ·  " .. tostring(info.Category), Value=info.Name}
		end
	end
	local featurePicker = Components.Dropdown(bindCard, {Name="KeybindFeaturePicker", Options=featureChoices, Placeholder="Choose a registered feature...", Searchable=true, Width=250, Height=28, MaxPopupHeight=190, UserInputService=uis, OnChanged=function(value)
		targetInput.Text = tostring(value or "")
	end}, scope)
	featurePicker.Position = UDim2.fromOffset(12,10)
	featurePicker.Size = UDim2.new(1,-24,0,28)
	local valueInput = Instance.new("TextBox")
	valueInput.Name = "KeybindValue"; valueInput.Size = UDim2.new(1,-24,0,28); valueInput.Position = UDim2.fromOffset(12,78)
	valueInput.BackgroundColor3 = theme.Surface or theme.Background; valueInput.TextColor3 = theme.Text; valueInput.PlaceholderColor3 = theme.Muted
	valueInput.PlaceholderText = "Value for SetValue (e.g. 32 for WalkSpeed)"; valueInput.Text = ""; valueInput.TextSize = 10
	valueInput.Font = Components.Font.Regular; valueInput.ClearTextOnFocus = false; valueInput.TextXAlignment = Enum.TextXAlignment.Left
	valueInput.Parent = bindCard; Components.Corner(5).Parent = valueInput; Components.Stroke(theme.Border, 0.55, 1).Parent = valueInput
	local chosenActionLabel = text(bindCard, "Action: ToggleFeature", UDim2.new(1,-24,0,16), UDim2.fromOffset(12,110), theme.Text, 10)
	local keyButton
	keyButton = Components.Button({Name="CaptureKey", Size=UDim2.new(0.48,-8,0,30), Position=UDim2.new(0,12,0,136), Text="Press to choose key", TextSize=10, TextColor3=theme.Text, BackgroundColor3=theme.Surface3 or theme.Surface, CornerRadius=5, Parent=bindCard}, function()
		capturedKey = nil
		jk.KeybindCaptureActive = true
		keyButton.Text = "Press any keyboard key..."
	end, scope)
	scope:OnCleanup(function() jk.KeybindCaptureActive = false end)
	local addButton = Components.Button({Name="AddKeybind", Size=UDim2.new(0.48,-8,0,30), Position=UDim2.new(0.52,0,0,136), Text="Add binding", TextSize=10, TextColor3=theme.Text, BackgroundColor3=theme.Accent, CornerRadius=5, Parent=bindCard}, function()
		if not capturedKey then
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "Choose a keyboard key first.", "Warning", 4) end
			return
		end
		local target = targetInput.Text:gsub("^%s+", ""):gsub("%s+$", "")
		local value = valueInput.Text:gsub("^%s+", ""):gsub("%s+$", "")
		if selectedAction == "ToggleFeature" or selectedAction == "SetValue" or selectedAction == "ExecuteCommand" then
			if target == "" then if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "This action needs a feature name or command text.", "Warning", 4) end; return end
		end
		if selectedAction == "SetValue" and (tonumber(value) == nil or tonumber(value) ~= tonumber(value)) then
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "SetValue requires a numeric value.", "Warning", 4) end
			return
		end
		local bindings = jk.State:Get("settings.keybinds.bindings")
		if type(bindings) ~= "table" then bindings = {} end
		if KeybindConfig.HasKey(bindings, capturedKey) then
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "That key is already assigned. Choose another key first.", "Warning", 4) end
			return
		end
		local id, count = KeybindConfig.NextId(bindings)
		if count >= 24 then if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "The limit is 24 bindings. Remove one before adding another.", "Warning", 4) end; return end
		local binding = { Key = capturedKey, Action = selectedAction, Target = target, Value = value, Enabled = true, ButtonVisible = true, ButtonEnabled = true }
		jk.State:Set("settings.keybinds.bindings." .. id, binding)
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Keybinds", "Added " .. capturedKey .. " -> " .. selectedAction .. ".", "Success", 4) end
		-- Add the new row immediately; persistence is handled by the shared State subscriber.
		bindingRow(id, binding, "Keybind_")
		capturedKey = nil; jk.KeybindCaptureActive = false; keyButton.Text = "Press to choose key"
		targetInput.Text = ""; valueInput.Text = ""
	end, scope)
	if uis then
		scope:Connect(uis.InputBegan, function(io, processed)
			if not capturedKey and keyButton.Text == "Press any keyboard key..." then
				if not processed and not uis:GetFocusedTextBox() and io.UserInputType == Enum.UserInputType.Keyboard and io.KeyCode ~= Enum.KeyCode.Unknown then
					capturedKey = io.KeyCode.Name
					jk.KeybindCaptureActive = false
					keyButton.Text = "Key: " .. capturedKey
				end
			end
		end)
	end
	local actionChoices = {
		{"Feature toggle", "ToggleFeature"}, {"Set numeric value", "SetValue"},
		{"Run Admin command", "ExecuteCommand"}, {"Toggle menu", "UIToggle"},
		{"Open menu", "UIOpen"}, {"Hide menu", "UIHide"}, {"Minimize menu", "UIMinimize"},
	}
	local actionCard = card(parent, "KeybindActions", #actionChoices * 30 + 12, theme); actionCard.LayoutOrder = order; order += 1
	for index, choice in ipairs(actionChoices) do
		local selected = choice[2] == selectedAction
		local choiceButton = Components.Button({Name="KeybindAction_" .. choice[2], Size=UDim2.new(1,-16,0,26), Position=UDim2.fromOffset(8,6+(index-1)*30), Text=(selected and "•  " or "    ") .. choice[1], TextSize=9, TextXAlignment=Enum.TextXAlignment.Left, TextColor3=selected and theme.Accent or theme.Text, BackgroundColor3=theme.Surface3 or theme.Surface, CornerRadius=4, Parent=actionCard}, function()
			selectedAction = choice[2]
			chosenActionLabel.Text = "Action: " .. selectedAction
			for _, child in ipairs(actionCard:GetChildren()) do
				if child:IsA("TextButton") then child.TextColor3 = child.Name == "KeybindAction_" .. selectedAction and theme.Accent or theme.Text end
			end
		end, scope)
	end
	local keybindHelp = note(parent, "Supported keybind actions", "ToggleFeature: target is a registered feature name. SetValue: target is a numeric feature control such as WalkSpeed or JumpPower; value is the number to apply. ExecuteCommand: target is command text, with or without the Admin prefix. UI actions toggle, open, hide, or minimize the menu. Avoid assigning the same key to conflicting actions.", order, theme, 84); order += 1
	local savedBindings = jk.State:Get("settings.keybinds.bindings")
	if type(savedBindings) == "table" then
		local ids = {}; for id in pairs(savedBindings) do ids[#ids+1] = id end; table.sort(ids)
		for _, id in ipairs(ids) do
			local binding = savedBindings[id]
			if type(binding) == "table" and type(binding.Key) == "string" then
				bindingRow(id, binding, "SavedKeybind_")
			end
		end
	end


end

return Panel
