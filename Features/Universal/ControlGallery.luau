-- Features/Universal/ControlGallery: a UI-only showcase of every control in UI/Controls.
-- The modules do nothing when enabled; they exist so each style can be checked against every control type,
-- and as copy-paste examples for new features. Remove "Features/Universal/ControlGallery" from
-- Games/Universal.luau to ship without it.
local CATEGORY = "Controls"

local function gallery(name, description, ui)
	return {
		Name = name,
		Description = description,
		Category = CATEGORY,
		Type = "Feature",
		DefaultState = false,
		Hidden = true,
		UI = ui,
		Start = function() end,
	}
end

return {
	gallery("GallerySlider", "Slider with suffix; tap the value to reset to 16", {
		Control = "Slider", StatePath = "settings.gallery.slider", Value = 16, Default = 16, Minimum = 0, Maximum = 100, Step = 1, Suffix = " st",
	}),
	gallery("GalleryRange", "Two-knob range; value is { Min, Max }", {
		Control = "RangeSlider", StatePath = "settings.gallery.range", Minimum = 0, Maximum = 100, Step = 5, MinGap = 10, Low = 20, High = 70,
	}),
	gallery("GalleryNumbers", "Stepper (hold to repeat), typed number, and a stacked slider in one row", {
		Control = "Group",
		Controls = {
			{ Caption = "Stepper", Control = "Stepper", StatePath = "settings.gallery.stepper", Value = 5, Minimum = 0, Maximum = 20, Step = 1 },
			{ Caption = "Typed", Control = "NumberInput", StatePath = "settings.gallery.number", Value = 1.5, Minimum = 0, Maximum = 10, Step = 0.5, Suffix = " s" },
			{ Caption = "Wide slider", Control = "Slider", Layout = "Stack", StatePath = "settings.gallery.wide", Value = 40, Minimum = 0, Maximum = 100, Step = 1 },
		},
	}),
	gallery("GalleryChoices", "Segmented, searchable dropdown with records, and a checklist", {
		Control = "Group",
		Controls = {
			{ Caption = "Mode", Control = "Segmented", StatePath = "settings.gallery.mode", Options = { "Low", "Mid", "High" }, Value = "Mid" },
			{
				Caption = "Quality", Control = "Dropdown", StatePath = "settings.gallery.quality", Value = 60, Width = 110,
				Options = { { Label = "30 FPS", Value = 30 }, { Label = "60 FPS", Value = 60 }, { Label = "120 FPS", Value = 120 }, { Label = "Uncapped", Value = 0 } },
			},
			{
				Caption = "Layers", Control = "Checklist", StatePath = "settings.gallery.layers", SelectAll = true, Columns = 2,
				Items = { "Shadows", "Bloom", "Blur", "Fog", { Label = "Locked", Value = "locked", Disabled = true } },
				Values = { Shadows = true, Fog = true },
			},
		},
	}),
	gallery("GalleryColor", "Color picker, setting toggle and keybind sharing one row", {
		Control = "Group",
		Controls = {
			{ Caption = "Accent", Control = "ColorPicker", StatePath = "settings.gallery.color", Value = "#749FFF" },
			{ Caption = "Enabled", Control = "Toggle", StatePath = "settings.gallery.flag", Value = true },
			{ Caption = "Hotkey", Control = "Keybind", StatePath = "settings.gallery.key", Value = "None" },
			{ Caption = "Name", Control = "TextInput", StatePath = "settings.gallery.text", Placeholder = "Type here", MaxLength = 16, Clearable = true },
		},
	}),
	gallery("GalleryLive", "Live read-only controls driven by Source callbacks and a console", {
		Control = "Group",
		Controls = {
			{ Caption = "Wave", Control = "Progress", Layout = "Stack", Percent = true, Source = function() return (math.sin(os.clock()) + 1) * 50 end, Refresh = 0.25 },
			{ Caption = "Clock", Control = "Status", Source = function()
				local second = os.time() % 10
				return string.format("T+%d", second), second < 4 and "Success" or (second < 8 and "Warning" or "Danger")
			end },
			{ Caption = "Uptime", Control = "Stat", Label = "SECONDS", Source = function() return string.format("%d", os.clock()) end },
			{
				Control = "Console", Height = 90, Timestamps = true,
				OnReady = function(handle)
					handle.Append("console ready", "Success")
					task.spawn(function()
						local count = 0
						while handle.Root.Parent do
							task.wait(2)
							count += 1
							if handle.Root.Parent then handle.Append("heartbeat " .. count, count % 5 == 0 and "Warn" or "Info") end
						end
					end)
				end,
			},
		},
	}),
	gallery("GalleryButtons", "Button variants: confirm step, cooldown and ghost", {
		Control = "Group",
		Controls = {
			{ Caption = "Primary", Control = "Button", Variant = "Primary", Label = "RUN", OnClick = function(handle) handle.SetLabel("DONE") end },
			{ Caption = "Danger", Control = "Button", Variant = "Danger", Label = "RESET", Confirm = true },
			{ Caption = "Cooldown", Control = "Button", Label = "SEND", Cooldown = 3 },
			{ Caption = "Ghost", Control = "Button", Variant = "Ghost", Label = "MORE" },
		},
	}),
	gallery("GalleryCustom", "Custom control: any GuiObject inside the shared row layout and info card", {
		Control = "Group",
		Controls = {
			{ Control = "Box", Title = "Heads up", Tone = "Warning", Text = "Box cards grow with their text and keep the row layout in sync across all three styles." },
			{
				Caption = "Custom", Control = "Custom", Width = 120, Height = 28,
				Build = function(holder)
					local bar = Instance.new("Frame")
					bar.Size = UDim2.new(1, 0, 0, 6)
					bar.Position = UDim2.new(0, 0, 0.5, -3)
					bar.BackgroundColor3 = Color3.fromRGB(116, 159, 255)
					bar.BorderSizePixel = 0
					bar.Parent = holder
					local corner = Instance.new("UICorner")
					corner.CornerRadius = UDim.new(1, 0)
					corner.Parent = bar
				end,
			},
		},
	}),
}
