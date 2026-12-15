-- Features/Universal/Lab: "Controls Lab" showcase for the extended UI controls (UI/Controls.luau).
-- Pure UI demos: nothing here touches the game. Use it to check how every control renders in each style,
-- and as copy-paste reference for new modules.
local jkRef

local function notify(text)
	if jkRef and jkRef.UI then jkRef.UI:Notify("Controls Lab", text, "Info", 3) end
end

local function setting(path, fallback)
	if not jkRef then return fallback end
	local ok, value = pcall(jkRef.State.Get, jkRef.State, path)
	if ok and value ~= nil then return value end
	return fallback
end

local function demo(def)
	def.Category = "Controls Lab"
	def.Type = "Feature"
	def.DefaultState = false
	def.Hidden = true
	def.Init = function(env) jkRef = env.Jkrouzt end
	return def
end

return {
	demo({
		Name = "LabLabel",
		Description = "Label with Poll: refreshes itself every second",
		UI = { Control = "Label", Width = 120, Poll = function() return os.date("%H:%M:%S") end, PollInterval = 1, Bold = true },
	}),
	demo({
		Name = "LabBox",
		Description = "Box: full-width info panel (Poll can update text and color)",
		UI = { Control = "Box", Title = "Server clock", Text = "Waiting for first update…", Color = Color3.fromRGB(116, 159, 255), Height = 60,
			Poll = function() return "Server time " .. string.format("%.0f", workspace.DistributedGameTime) .. "s" end, PollInterval = 2 },
	}),
	demo({
		Name = "LabProgress",
		Description = "Progress with Poll and color thresholds",
		UI = { Control = "Progress", Minimum = 0, Maximum = 60, Width = 130, Thresholds = true, ValueSuffix = "s",
			Poll = function() return os.time() % 60 end, PollInterval = 1 },
	}),
	demo({
		Name = "LabStepper",
		Description = "Stepper: +/- with press-and-hold repeat",
		UI = { Control = "Stepper", StatePath = "settings.lab.stepper", Value = 10, Minimum = 0, Maximum = 50, Step = 5, ValueSuffix = " px", Width = 132 },
	}),
	demo({
		Name = "LabSegmented",
		Description = "Segmented: pick one option (3 or fewer stay inline)",
		UI = { Control = "Segmented", StatePath = "settings.lab.quality", Options = { "Low", "Medium", "High" }, Value = "Medium", Width = 170 },
	}),
	demo({
		Name = "LabDependent",
		Description = "Disabled unless Segmented is set to High (Enabled = function)",
		UI = { Control = "Stepper", StatePath = "settings.lab.dependent", Value = 1, Minimum = 1, Maximum = 5, Width = 132,
			Enabled = function() return setting("settings.lab.quality", "Medium") == "High" end, PollInterval = 0.5 },
	}),
	demo({
		Name = "LabTextInput",
		Description = "TextInput saved to settings (applies on Enter or focus lost)",
		UI = { Control = "TextInput", StatePath = "settings.lab.text", Placeholder = "Type a note…", Width = 170, MaxLength = 40 },
	}),
	demo({
		Name = "LabNumber",
		Description = "Numeric TextInput: filters letters and clamps to 0–500",
		UI = { Control = "TextInput", StatePath = "settings.lab.number", Numeric = true, Minimum = 0, Maximum = 500, Integer = true, Value = 100, Width = 110 },
	}),
	demo({
		Name = "LabChoices",
		Description = "Segmented with many options becomes a full-width block",
		UI = { Control = "Segmented", StatePath = "settings.lab.mode", Options = { "Auto", "Day", "Dusk", "Night", "Custom" }, Value = "Auto" },
	}),
	demo({
		Name = "LabChecklist",
		Description = "Checklist: multi-select options stored as a table",
		UI = { Control = "Checklist", StatePath = "settings.lab.checks", Items = {
			{ Label = "Show notifications", Value = "notify", Checked = true },
			{ Label = "Remember window position", Value = "remember", Checked = true },
			{ Label = "Compact spacing", Value = "compact" },
		} },
	}),
	demo({
		Name = "LabColor",
		Description = "ColorPicker: palette swatches plus a #RRGGBB field",
		UI = { Control = "ColorPicker", StatePath = "settings.lab.color", Value = "#749FFF", Columns = 6 },
	}),
	demo({
		Name = "LabConfirm",
		Description = "ActionButton with confirm step and cooldown",
		UI = { Control = "ActionButton", ButtonLabel = "RESET", Confirm = true, ConfirmLabel = "SURE?", Cooldown = 2, Style = "Danger", Width = 96,
			OnClick = function() notify("Confirmed action ran") end },
	}),
}
