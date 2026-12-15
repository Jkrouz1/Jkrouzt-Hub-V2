-- UI/ThemeEditor: custom theme management for Settings (shared by Modern, Classic and Mobile).
-- Reuses Widgets.ColorPicker and Components.Dropdown/Button/Card. All data rules live in Core/ThemeStore; this file only
-- renders them. The open editor and its unsaved draft are kept in runtime state (runtime.themeEditor), so they survive the
-- interface rebuild that applying a theme triggers. Nothing here is persisted except through ThemeStore.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Widgets = ctx.Require("UI/Widgets")
local Lifecycle = ctx.Require("Core/Lifecycle")
local ThemeStore = ctx.Require("Core/ThemeStore")
local BackgroundMount = ctx.Require("UI/Constellation")

local Editor = {}

local PATH_EDITOR = "runtime.themeEditor"
local GAP = 8
local ROW = 34
local GROUPS = { "Surfaces", "Accent", "Text", "Borders", "Status" }
local CONTRAST_CHECKS = {
	{ "Primary text on main surface", "Text", "Surface", 4.5 },
	{ "Primary text on controls", "Text", "Surface3", 4.5 },
	{ "Secondary text on panels", "Muted", "Surface2", 3 },
	{ "Accent on main surface", "Accent", "Surface", 3 },
}

function Editor.Render(parent, jk, theme, scope, order)
	local state = jk.State
	local uis = jk.Services and jk.Services.UserInputService
	local sub = Lifecycle.Scope.new("ThemeEditor", jk.Log)
	scope:OnCleanup(function()
		sub:Destroy()
	end)

	local container = Components.New("Frame", {
		Name = "CustomThemes",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -4, 0, 10),
		LayoutOrder = order,
		Parent = parent,
	}, {
		Components.New("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }),
	})

	-- UI-local session values that must outlive a rebuild of this region.
	local pendingStatus, headerStatus = nil, nil
	local createNameText = ""
	local createBase = nil
	local resetPending = nil -- nil | "theme" | "all"

	-- ------------------------------------------------------------ small helpers
	local function notify(title, body, kind)
		if jk.UI and jk.UI.Notify then
			jk.UI:Notify(title, body, kind or "Info", 4)
		end
	end

	local function refreshInterface()
		if jk.UI and jk.UI.Regenerate and jk.UI.GetStyle then
			local ok, err = jk.UI:Regenerate(jk.UI:GetStyle())
			if not ok then
				jk.Log:Warn("Theme", "interface refresh failed: %s", tostring(err))
			end
		end
	end

	local function text(parentFrame, value, size, position, color, textSize, wrap)
		return Components.Label({
			Parent = parentFrame, Text = value, Size = size, Position = position, TextColor3 = color,
			TextSize = textSize or 10, TextWrapped = wrap == true, TextYAlignment = wrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
		})
	end

	local function newCard(name, background)
		return Components.Card(container, {
			Name = name, Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = background or theme.Surface2 or theme.Surface,
			StrokeTransparency = 0.65, Radius = 7,
		})
	end

	local function button(parentFrame, name, caption, size, position, callback, textColor)
		return Components.Button({
			Name = name, Size = size, Position = position, Text = caption, TextSize = 9, TextColor3 = textColor or theme.Text,
			BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, Parent = parentFrame,
		}, callback, sub)
	end

	-- Two-step button: the first press arms it (label changes, danger color), the second within 4s performs the action.
	local function armedButton(parentFrame, name, idle, armedCaption, size, position, action, idleColor)
		local armed = false
		local b
		b = button(parentFrame, name, idle, size, position, function()
			if not armed then
				armed = true
				b.Text = armedCaption
				Components.SetButtonTextColor(b, theme.Danger or theme.Accent)
				sub:Delay(4, function()
					if armed then
						armed = false
						b.Text = idle
						Components.SetButtonTextColor(b, idleColor or theme.Text)
					end
				end)
			else
				armed = false
				action()
			end
		end, idleColor)
		return b
	end

	local function newTextBox(parentFrame, name, value, placeholder, size, position)
		local box = Instance.new("TextBox")
		box.Name = name
		box.Size = size
		box.Position = position
		box.BackgroundColor3 = theme.Surface or theme.Background
		box.TextColor3 = theme.Text
		box.PlaceholderColor3 = theme.Muted
		box.PlaceholderText = placeholder
		box.Text = value or ""
		box.TextSize = 10
		box.Font = Components.Font.Regular
		box.ClearTextOnFocus = false
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.Parent = parentFrame
		Components.Corner(5).Parent = box
		Components.Stroke(theme.Border, 0.55, 1).Parent = box
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 8)
		padding.Parent = box
		return box
	end

	-- ------------------------------------------------------------ editor state (runtime only)
	local function activeEditor()
		local e = state:Get(PATH_EDITOR)
		if type(e) == "table" and type(e.Id) == "string" then
			local saved = ThemeStore.Get(state, e.Id)
			if saved then
				return e, saved
			end
		end
		return nil
	end

	local function mergedColors(saved, draft)
		local out = {}
		for _, property in ipairs(ThemeStore.Properties) do
			local fromDraft = type(draft) == "table" and ThemeStore.NormalizeHex(draft[property.Key]) or nil
			out[property.Key] = fromDraft or saved.Colors[property.Key]
		end
		return out
	end

	local function isDirty(saved, merged)
		for _, property in ipairs(ThemeStore.Properties) do
			if merged[property.Key] ~= saved.Colors[property.Key] then
				return true
			end
		end
		return false
	end

	local function mergedBackground(saved, draft)
		local source = type(draft) == "table" and draft.Background or nil
		if type(source) ~= "table" then source = saved.BackgroundAnimation end
		return ThemeStore.NormalizeBackground(source)
	end

	local function backgroundDirty(saved, current)
		if saved.BackgroundAnimation.Style ~= current.Style then return true end
		for style, values in pairs(ThemeStore.BackgroundDefaults) do
			if style ~= "Style" then
				for key in pairs(values) do
					if (saved.BackgroundAnimation[style] or {})[key] ~= (current[style] or {})[key] then return true end
				end
			end
		end
		return false
	end

	local function colorOf(hex)
		return Widgets.HexToColor(hex) or theme.Accent
	end

	-- ------------------------------------------------------------ build
	local build

	build = function()
		sub:Cleanup()
		for _, child in ipairs(container:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end
		local total, count = 0, 0
		local function place(frame, height)
			count = count + 1
			frame.LayoutOrder = count
			frame.Size = UDim2.new(1, 0, 0, height)
			total = total + height + (count > 1 and GAP or 0)
			return frame
		end
		local function heading(name, title, description)
			place(Components.Section(container, { Name = name, Title = title, Description = description, Size = UDim2.new(1, 0, 0, 42) }), 42)
		end

		local list = ThemeStore.List(state)
		local editing, editingSaved = activeEditor()
		local editingMerged = editing and mergedColors(editingSaved, editing.Draft) or nil
		local editingBackground = editing and mergedBackground(editingSaved, editing.Draft) or nil
		local editingDirty = editing and (isDirty(editingSaved, editingMerged) or backgroundDirty(editingSaved, editingBackground)) or false

		-- ---- saved themes
		heading("CustomThemesHeading", "CUSTOM THEMES", "Save your own palettes. Built-in themes stay protected; start a new theme from one of them.")
		if #list == 0 then
			local empty = place(newCard("NoCustomThemes"), 58)
			text(empty, "NO CUSTOM THEMES YET", UDim2.new(1, -24, 0, 17), UDim2.fromOffset(12, 8), theme.Text, 10)
			text(empty, "Create one below. Each theme is saved separately and applies to every UI style.", UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 27), theme.Muted, 9, true)
		end
		for _, entry in ipairs(list) do
			local active = ThemeStore.IsSelected(state, entry.Id)
			local entryTheme = ThemeStore.Get(state, entry.Id)
			local row = place(newCard("Custom_" .. entry.Id), 88)
			local nameLabel = text(row, entry.Name, UDim2.new(1, -110, 0, 18), UDim2.fromOffset(12, 8), active and theme.Accent or theme.Text, 11)
			nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
			local tag = text(row, active and "ACTIVE" or ("Based on " .. entry.Base), UDim2.new(0, 100, 0, 18), UDim2.new(1, -112, 0, 8), active and theme.Accent or theme.Faint, 9)
			tag.TextXAlignment = Enum.TextXAlignment.Right
			if entryTheme then
				for index, key in ipairs({ "Background", "Surface2", "Accent", "Text" }) do
					Components.New("Frame", {
						Size = UDim2.fromOffset(18, 12), Position = UDim2.fromOffset(12 + (index - 1) * 22, 31), BorderSizePixel = 0,
						BackgroundColor3 = colorOf(entryTheme.Colors[key]), Parent = row,
					}, { Components.Corner(3), Components.Stroke(theme.Border, 0.6, 1) })
				end
			end
			local buttonSize = UDim2.new(0.25, -6, 0, 28)
			local function slot(index) return UDim2.new((index - 1) * 0.25, 3, 0, 52) end
			button(row, "Use_" .. entry.Id, active and "In use" or "Use", buttonSize, slot(1), function()
				local ok, err = ThemeStore.Select(state, ThemeStore.SelectionFor(entry.Id))
				if not ok then
					notify("Theme", tostring(err), "Warning")
					return
				end
				notify("Appearance", "Theme set to " .. entry.Name .. ". Rebuilding the current interface...", "Info")
				refreshInterface()
			end, active and theme.Accent or theme.Text)

			local function openThis()
				state:Set(PATH_EDITOR, { Id = entry.Id, Draft = {} })
				headerStatus = nil
				build()
			end
			local editCaption = (editing and editing.Id == entry.Id) and "Editing" or "Edit"
			if editing and editing.Id ~= entry.Id and editingDirty then
				armedButton(row, "Edit_" .. entry.Id, "Edit", "Discard edits?", buttonSize, slot(2), openThis)
			else
				button(row, "Edit_" .. entry.Id, editCaption, buttonSize, slot(2), openThis, (editing and editing.Id == entry.Id) and theme.Accent or theme.Text)
			end
			button(row, "Copy_" .. entry.Id, "Duplicate", buttonSize, slot(3), function()
				local ok, result = ThemeStore.Duplicate(state, entry.Id)
				if ok then
					notify("Theme", "Created a copy of " .. entry.Name .. ".", "Info")
				else
					pendingStatus = tostring(result)
					notify("Theme", tostring(result), "Warning")
				end
				build()
			end)
			armedButton(row, "Delete_" .. entry.Id, "Delete", "Confirm?", buttonSize, slot(4), function()
				local ok, wasActive = ThemeStore.Delete(state, entry.Id)
				if not ok then
					notify("Theme", tostring(wasActive), "Warning")
					build()
					return
				end
				notify("Theme", "Deleted " .. entry.Name .. (wasActive and ". Switched to the Default theme." or "."), "Info")
				if wasActive then
					refreshInterface()
				else
					build()
				end
			end, theme.Muted)
		end

		-- ---- create
		do
			local selectionRaw = ThemeStore.SelectedRaw(state)
			if not createBase then
				createBase = selectionRaw
			end
			local options = {}
			local baseKnown = false
			for _, name in ipairs(ThemeStore.BuiltIn) do
				options[#options + 1] = { Label = name, Value = name }
				if name == createBase then baseKnown = true end
			end
			for _, entry in ipairs(list) do
				local value = ThemeStore.SelectionFor(entry.Id)
				options[#options + 1] = { Label = entry.Name .. " (custom)", Value = value }
				if value == createBase then baseKnown = true end
			end
			if not baseKnown then
				createBase = "Default"
			end

			local create = place(newCard("NewCustomTheme"), 130)
			text(create, "NEW THEME", UDim2.new(1, -24, 0, 17), UDim2.fromOffset(12, 8), theme.Text, 10)
			local nameBox = newTextBox(create, "NewThemeName", createNameText, "Theme name (up to " .. ThemeStore.MaxNameLength .. " characters)", UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 28))
			sub:Connect(nameBox:GetPropertyChangedSignal("Text"), function()
				createNameText = nameBox.Text
			end)
			text(create, "Start from", UDim2.fromOffset(70, 28), UDim2.fromOffset(12, 62), theme.Muted, 9)
			local picker = Components.Dropdown(create, {
				Name = "NewThemeBase", Options = options, Value = createBase, Width = 150, Height = 28, MaxPopupHeight = 190,
				UserInputService = uis, OnChanged = function(value) createBase = value end,
			}, sub)
			picker.Root.Position = UDim2.fromOffset(84, 62)
			picker.Root.Size = UDim2.fromOffset(150, 28)
			button(create, "CreateTheme", "Create", UDim2.fromOffset(78, 28), UDim2.new(1, -90, 0, 62), function()
				local ok, result = ThemeStore.Create(state, nameBox.Text, createBase)
				if ok then
					createNameText = ""
					pendingStatus = nil
					state:Set(PATH_EDITOR, { Id = result, Draft = {} })
					headerStatus = nil
					notify("Theme", "Theme created. Adjust its colors below, then Save.", "Info")
				else
					pendingStatus = tostring(result)
				end
				build()
			end, theme.Accent)
			local statusLabel = text(create, pendingStatus or ("Saved themes: " .. #list .. " of " .. ThemeStore.MaxThemes), UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, 96), pendingStatus and (theme.Danger or theme.Warning) or theme.Faint, 9, true)
			statusLabel.Name = "CreateStatus"
		end

		-- ---- editor
		if editing and editingSaved then
			local live = {} -- references updated while a color is dragged
			local currentMerged = editingMerged
			local currentBackground = editingBackground

			heading("ThemeEditorHeading", "EDIT THEME", "Changes are a draft until you press Save. Save & Apply also rebuilds the interface with this theme.")

			local header = place(newCard("ThemeEditorHeader"), 160)
			text(header, "EDITING", UDim2.new(0, 80, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			live.Dirty = text(header, "", UDim2.new(1, -100, 0, 14), UDim2.new(0, 90, 0, 8), theme.Muted, 9)
			live.Dirty.TextXAlignment = Enum.TextXAlignment.Right
			local renameBox = newTextBox(header, "ThemeName", editingSaved.Name, "Theme name", UDim2.new(1, -112, 0, 28), UDim2.fromOffset(12, 26))
			button(header, "RenameTheme", "Rename", UDim2.fromOffset(88, 28), UDim2.new(1, -100, 0, 26), function()
				local ok, result = ThemeStore.Rename(state, editing.Id, renameBox.Text)
				headerStatus = ok and { "Renamed to " .. tostring(result) .. ".", false } or { tostring(result), true }
				build()
			end)
			local repairedCount = #editingSaved.Repaired
			local statusText = headerStatus and headerStatus[1] or (repairedCount > 0 and (repairedCount .. " saved value(s) were invalid and use base colors. Save to keep the repair.") or "")
			local statusIsError = (headerStatus and headerStatus[2]) or (not headerStatus and repairedCount > 0)
			text(header, statusText, UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 58), statusIsError and (theme.Danger or theme.Warning) or theme.Muted, 9, true)

			local half = UDim2.new(0.5, -6, 0, 28)
			local function saveDraft()
				local ok, err = ThemeStore.Save(state, editing.Id, { Colors = currentMerged, BackgroundAnimation = currentBackground })
				if ok then
					state:Set(PATH_EDITOR .. ".Draft", {})
					headerStatus = { "Saved.", false }
					return true
				end
				headerStatus = { tostring(err), true }
				return false
			end
			button(header, "SaveTheme", "Save", half, UDim2.new(0, 3, 0, 92), function()
				if saveDraft() then
					headerStatus = { ThemeStore.IsSelected(state, editing.Id) and "Saved. Press Save & Apply to refresh the interface." or "Saved.", false }
				end
				build()
			end, theme.Accent)
			button(header, "SaveApplyTheme", "Save & Apply", half, UDim2.new(0.5, 3, 0, 92), function()
				if not saveDraft() then
					build()
					return
				end
				ThemeStore.Select(state, ThemeStore.SelectionFor(editing.Id))
				notify("Appearance", "Theme saved and applied. Rebuilding the current interface...", "Info")
				refreshInterface()
			end, theme.Accent)
			button(header, "RevertTheme", "Revert draft", half, UDim2.new(0, 3, 0, 124), function()
				state:Set(PATH_EDITOR .. ".Draft", {})
				headerStatus = { "Draft reverted to the saved colors.", false }
				build()
			end)
			local function closeEditor()
				state:Set(PATH_EDITOR, nil)
				headerStatus = nil
				build()
			end
			if editingDirty then
				armedButton(header, "CloseEditor", "Close editor", "Discard & close?", half, UDim2.new(0.5, 3, 0, 124), closeEditor)
			else
				button(header, "CloseEditor", "Close editor", half, UDim2.new(0.5, 3, 0, 124), closeEditor)
			end

			-- preview: a small stand-in for the real interface, updated live while dragging
			local previewCard = place(newCard("ThemePreview"), 132)
			local pv = {}
			pv.Bg = Components.New("Frame", { Name = "PreviewBackground", Size = UDim2.new(1, -16, 1, -16), Position = UDim2.fromOffset(8, 8), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.Background), Parent = previewCard }, { Components.Corner(6) })
			pv.Bg.ClipsDescendants = true
			local previewScope = Lifecycle.Scope.new("ThemeBackgroundPreview", jk.Log)
			sub:OnCleanup(function() previewScope:Destroy() end)
			local function previewColors()
				local colors = {}
				for key, value in pairs(currentMerged) do colors[key] = colorOf(value) end
				return colors
			end
			local function previewTheme()
				local result = {}
				for key, value in pairs(theme) do result[key] = value end
				for key, value in pairs(previewColors()) do result[key] = value end
				result.BackgroundAnimation = currentBackground
				return result
			end
			local backgroundPreview = BackgroundMount.Mount(pv.Bg, jk, previewTheme(), previewScope, { ZIndex = 0, Preview = true })
			local backgroundKey = ThemeStore.BackgroundKey(currentBackground.Style) or "Constellations"
			pv.BgStroke = Components.Stroke(colorOf(currentMerged.Border), 0.3, 1); pv.BgStroke.Parent = pv.Bg
			pv.Panel = Components.New("Frame", { Size = UDim2.new(1, -20, 0, 58), Position = UDim2.fromOffset(10, 10), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.Surface2), Parent = pv.Bg }, { Components.Corner(5) })
			pv.PanelStroke = Components.Stroke(colorOf(currentMerged.BorderSoft), 0.2, 1); pv.PanelStroke.Parent = pv.Panel
			pv.Title = text(pv.Panel, "Preview panel", UDim2.new(1, -90, 0, 18), UDim2.fromOffset(10, 8), colorOf(currentMerged.Text), 11)
			pv.Body = text(pv.Panel, "Secondary text sits here", UDim2.new(1, -90, 0, 14), UDim2.fromOffset(10, 26), colorOf(currentMerged.Muted), 9)
			pv.Hint = text(pv.Panel, "Hint text", UDim2.new(1, -90, 0, 14), UDim2.fromOffset(10, 40), colorOf(currentMerged.Faint), 9)
			pv.Dots = {}
			for index, key in ipairs({ "Success", "Warning", "Danger" }) do
				pv.Dots[key] = Components.New("Frame", { Size = UDim2.fromOffset(10, 10), Position = UDim2.new(1, -22 - (index - 1) * 16, 0, 12), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged[key]), Parent = pv.Panel }, { Components.Corner(5) })
			end
			pv.Control = Components.New("Frame", { Size = UDim2.fromOffset(86, 24), Position = UDim2.fromOffset(10, 76), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.Surface3), Parent = pv.Bg }, { Components.Corner(5) })
			pv.ControlText = text(pv.Control, "Control", UDim2.fromScale(1, 1), UDim2.new(), colorOf(currentMerged.Text), 9)
			pv.ControlText.TextXAlignment = Enum.TextXAlignment.Center
			pv.Hover = Components.New("Frame", { Size = UDim2.fromOffset(86, 24), Position = UDim2.fromOffset(104, 76), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.Surface4), Parent = pv.Bg }, { Components.Corner(5) })
			pv.HoverText = text(pv.Hover, "Hover", UDim2.fromScale(1, 1), UDim2.new(), colorOf(currentMerged.Text), 9)
			pv.HoverText.TextXAlignment = Enum.TextXAlignment.Center
			pv.Selected = Components.New("Frame", { Size = UDim2.fromOffset(110, 24), Position = UDim2.fromOffset(198, 76), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.AccentWash), Parent = pv.Bg }, { Components.Corner(5) })
			pv.SelectedBar = Components.New("Frame", { Size = UDim2.new(0, 3, 0, 14), Position = UDim2.fromOffset(0, 5), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.Accent), Parent = pv.Selected })
			pv.SelectedText = text(pv.Selected, "Selected", UDim2.new(1, -12, 1, 0), UDim2.fromOffset(10, 0), colorOf(currentMerged.Accent), 9)
			pv.Strong = Components.New("Frame", { Size = UDim2.fromOffset(36, 4), Position = UDim2.fromOffset(10, 106), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.AccentStrong), Parent = pv.Bg }, { Components.Corner(2) })
			pv.Soft = Components.New("Frame", { Size = UDim2.fromOffset(36, 4), Position = UDim2.fromOffset(50, 106), BorderSizePixel = 0, BackgroundColor3 = colorOf(currentMerged.AccentSoft), Parent = pv.Bg }, { Components.Corner(2) })

			-- contrast readout (WCAG ratio), advisory only: it never blocks a save
			local contrastCard = place(newCard("ThemeContrast"), 28 + #CONTRAST_CHECKS * 18)
			text(contrastCard, "READABILITY", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			live.Contrast = {}
			for index = 1, #CONTRAST_CHECKS do
				live.Contrast[index] = text(contrastCard, "", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 24 + (index - 1) * 18), theme.Muted, 9)
			end

			local function updateLive()
				local e = state:Get(PATH_EDITOR)
				currentMerged = mergedColors(editingSaved, e and e.Draft)
				currentBackground = mergedBackground(editingSaved, e and e.Draft)
				local c = currentMerged
				pv.Bg.BackgroundColor3 = colorOf(c.Background); pv.BgStroke.Color = colorOf(c.Border)
				pv.Panel.BackgroundColor3 = colorOf(c.Surface2); pv.PanelStroke.Color = colorOf(c.BorderSoft)
				pv.Title.TextColor3 = colorOf(c.Text); pv.Body.TextColor3 = colorOf(c.Muted); pv.Hint.TextColor3 = colorOf(c.Faint)
				for key, dot in pairs(pv.Dots) do dot.BackgroundColor3 = colorOf(c[key]) end
				pv.Control.BackgroundColor3 = colorOf(c.Surface3); pv.ControlText.TextColor3 = colorOf(c.Text)
				pv.Hover.BackgroundColor3 = colorOf(c.Surface4); pv.HoverText.TextColor3 = colorOf(c.Text)
				pv.Selected.BackgroundColor3 = colorOf(c.AccentWash); pv.SelectedBar.BackgroundColor3 = colorOf(c.Accent); pv.SelectedText.TextColor3 = colorOf(c.Accent)
				pv.Strong.BackgroundColor3 = colorOf(c.AccentStrong); pv.Soft.BackgroundColor3 = colorOf(c.AccentSoft)
				backgroundKey = ThemeStore.BackgroundKey(currentBackground.Style) or "Constellations"
				if backgroundPreview and backgroundPreview.Update then backgroundPreview.Update(currentBackground[backgroundKey], previewColors()) end
				for index, check in ipairs(CONTRAST_CHECKS) do
					local ratio = ThemeStore.Contrast(c[check[2]], c[check[3]]) or 1
					local good = ratio >= check[4]
					live.Contrast[index].Text = string.format("%s: %.1f:1 (%s)", check[1], ratio, good and "OK" or ("low, aim for " .. check[4] .. "+"))
					live.Contrast[index].TextColor3 = good and theme.Muted or (theme.Warning or theme.Muted)
				end
				local dirty = isDirty(editingSaved, c) or backgroundDirty(editingSaved, currentBackground)
				live.Dirty.Text = dirty and "Unsaved changes" or "All changes saved"
				live.Dirty.TextColor3 = dirty and (theme.Warning or theme.Accent) or theme.Muted
			end

			-- background animation settings are stored independently for each style in the custom theme record.
			local editorFieldCount = 0
			for key, range in pairs(ThemeStore.BackgroundRanges[currentBackground.Style] or {}) do if range ~= "color" then editorFieldCount += 1 end end
			editorFieldCount = math.min(editorFieldCount, 14)
			local hasBackgroundColor = (ThemeStore.BackgroundRanges[currentBackground.Style] or {}).Color == "color"
			local backgroundCard = place(newCard("ThemeBackgroundAnimation"), 66 + editorFieldCount * 34 + (hasBackgroundColor and 44 or 12))
			text(backgroundCard, "BACKGROUND ANIMATION", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 8), theme.Faint, 9)
			local backgroundStyles = { "Constellations", "Space Dust", "Star Fall", "Wireframe", "Topography", "Mosaic", "Image", "Gloss" }
			local stylePicker = Components.Dropdown(backgroundCard, { Name="ThemeBackgroundStyle", Options=backgroundStyles, Value=currentBackground.Style, Width=190, Height=28, UserInputService=uis, OnChanged=function(value)
				currentBackground.Style = value
				state:Set(PATH_EDITOR .. ".Draft.Background", currentBackground)
				build()
			end }, sub)
			stylePicker.Position = UDim2.fromOffset(12, 28)
			local updateBackgroundPreview
			local fields = {}
			for key, range in pairs(ThemeStore.BackgroundRanges[currentBackground.Style] or {}) do
				if range ~= "color" then fields[#fields + 1] = { Key=key, Range=range } end
			end
		-- choice-style settings (Shape, Mood) lead the list; everything else stays alphabetical
			local CHOICE_FIELDS = {
				Shape = { "Mixed", "Orb", "Ring", "Hexagon", "Rounded", "Droplet", "Speck" },
				Mood = { "Theme", "Ocean", "Neon", "Nebula", "Mint", "Night", "Rain" },
			}
			local FIELD_PRIORITY = { Shape = 1, Mood = 2 }
			table.sort(fields, function(a, b)
				local pa, pb = FIELD_PRIORITY[a.Key] or 99, FIELD_PRIORITY[b.Key] or 99
				if pa ~= pb then return pa < pb end
				return a.Key < b.Key
			end)
			local maxRows = 7
			for index = 1, math.min(#fields, 14) do
				local field = fields[index]
				local y = 66 + (index - 1) * 34
				text(backgroundCard, field.Key, UDim2.new(0, 102, 0, 26), UDim2.fromOffset(12, y), theme.Text, 9)
				local value = currentBackground[backgroundKey][field.Key]
				local choices = currentBackground.Style == "Gloss" and CHOICE_FIELDS[field.Key] or nil
				if choices then
					local picker = Components.Dropdown(backgroundCard, { Name="Background_"..field.Key, Options=choices, Value=choices[math.max(1, math.min(#choices, math.floor(value + 0.5)))], Width=155, Height=26, UserInputService=uis, OnChanged=function(label)
						for choiceIndex, name in ipairs(choices) do
							if name == label then
								currentBackground[backgroundKey][field.Key] = choiceIndex
								break
							end
						end
						state:Set(PATH_EDITOR .. ".Draft.Background", currentBackground)
						updateBackgroundPreview()
					end }, sub)
					picker.Position = UDim2.new(0, 124, 0, y)
				continue
				end
				local step = field.Range[2] <= 1 and 0.01 or (field.Range[2] <= 10 and 0.1 or 1)
				local slider = Components.Slider(backgroundCard, { Name="Background_"..field.Key, Value=value, Minimum=field.Range[1], Maximum=field.Range[2], Step=step, Width=155, Height=26, UserInputService=uis, OnChanged=function(nextValue)
					currentBackground[backgroundKey][field.Key] = nextValue
					state:Set(PATH_EDITOR .. ".Draft.Background", currentBackground)
					updateBackgroundPreview()
				end }, sub)
				slider.Root.Position = UDim2.new(0, 124, 0, y)
			end
			updateBackgroundPreview = function()
				local editorState = state:Get(PATH_EDITOR)
				currentBackground = mergedBackground(editingSaved, editorState and editorState.Draft)
				pv.Hint.Text = "Background: " .. currentBackground.Style
				backgroundKey = ThemeStore.BackgroundKey(currentBackground.Style) or "Constellations"
				if backgroundPreview and backgroundPreview.Update then backgroundPreview.Update(currentBackground[backgroundKey], previewColors()) end
			end
			local resetBackground = button(backgroundCard, "ResetBackgroundSettings", "Reset this style", UDim2.new(0, 112, 0, 26), UDim2.new(1, -124, 0, 28), function()
				local defaults = ThemeStore.NormalizeBackground(nil)
				local key = ThemeStore.BackgroundKey(currentBackground.Style) or "Constellations"
				currentBackground[key] = defaults[key]
				state:Set(PATH_EDITOR .. ".Draft.Background", currentBackground)
				build()
			end)
			local colorRange = ThemeStore.BackgroundRanges[currentBackground.Style] and ThemeStore.BackgroundRanges[currentBackground.Style].Color
			if colorRange == "color" then
				local colorY = 66 + editorFieldCount * 34 + 4
				text(backgroundCard, "Wave color", UDim2.new(0, 92, 0, 26), UDim2.fromOffset(12, colorY), theme.Text, 9)
				local colorPicker = Widgets.ColorPicker(backgroundCard, { Name="BackgroundWireframeColor", Value=currentBackground.Wireframe.Color, Width=116, Height=26, UserInputService=uis, OnChanged=function(_, hex)
					currentBackground.Wireframe.Color = ThemeStore.NormalizeHex(hex) or currentBackground.Wireframe.Color
					state:Set(PATH_EDITOR .. ".Draft.Background", currentBackground)
					updateBackgroundPreview()
				end }, sub)
				colorPicker.Root.Position = UDim2.fromOffset(116, colorY)
			end

			-- color rows, one card per group
			for _, group in ipairs(GROUPS) do
				local properties = {}
				for _, property in ipairs(ThemeStore.Properties) do
					if property.Group == group then properties[#properties + 1] = property end
				end
				if #properties > 0 then
					local groupCard = place(newCard("ThemeGroup_" .. group), 30 + #properties * ROW)
					text(groupCard, string.upper(group), UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
					for index, property in ipairs(properties) do
						local rowFrame = Components.New("Frame", { Name = "Row_" .. property.Key, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, ROW), Position = UDim2.fromOffset(0, 26 + (index - 1) * ROW), Parent = groupCard })
						local caption = text(rowFrame, property.Label, UDim2.new(1, -140, 1, 0), UDim2.fromOffset(12, 0), theme.Text, 10)
						caption.TextTruncate = Enum.TextTruncate.AtEnd
						local picker = Widgets.ColorPicker(rowFrame, {
							Name = "Color_" .. property.Key, Value = currentMerged[property.Key], Presets = false, Width = 116, Height = 26, UserInputService = uis,
							OnChanged = function(_, hex)
								state:Set(PATH_EDITOR .. ".Draft." .. property.Key, hex)
								updateLive()
							end,
						}, sub)
						picker.Root.AnchorPoint = Vector2.new(1, 0.5)
						picker.Root.Position = UDim2.new(1, -12, 0.5, 0)
					end
				end
			end
			updateLive()
		end

		-- ---- reset
		heading("ThemeResetHeading", "RESET APPEARANCE", "Both actions ask for confirmation first. Your keybinds, plugins, webhooks and Admin settings are never touched.")
		local resetCard = place(newCard("ThemeReset"), 84)
		button(resetCard, "ResetThemeCustomization", "Reset theme customization...", UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 10), function()
			resetPending = "theme"
			build()
		end)
		button(resetCard, "ResetAllToDefault", "Reset All to Default...", UDim2.new(1, -24, 0, 28), UDim2.fromOffset(12, 46), function()
			resetPending = "all"
			build()
		end, theme.Danger or theme.Text)

		if resetPending then
			local kind = resetPending
			local n = ThemeStore.Count(state)
			local confirm = place(newCard("ThemeResetConfirm"), 176)
			local title = kind == "all" and "RESET ALL TO DEFAULT?" or "RESET THEME CUSTOMIZATION?"
			local body
			if kind == "all" then
				body = "Switches to the Default theme and permanently deletes " .. n .. " saved custom theme(s). Also resets UI scale, the start-visible option, effect and reduced-motion settings, and the saved UI style (the style change applies the next time the hub starts). Built-in themes are unaffected. Keybinds, plugins, webhooks and Admin settings are NOT reset."
			else
				body = "Switches to the Default theme and permanently deletes " .. n .. " saved custom theme(s). Built-in themes, UI scale, keybinds, plugins and webhooks are not changed."
			end
			text(confirm, title, UDim2.new(1, -24, 0, 17), UDim2.fromOffset(12, 8), theme.Danger or theme.Text, 10)
			text(confirm, body, UDim2.new(1, -24, 0, 96), UDim2.fromOffset(12, 28), theme.Muted, 9, true)
			button(confirm, "ConfirmReset", "Confirm reset", UDim2.new(0.5, -6, 0, 28), UDim2.new(0, 3, 1, -38), function()
				local removed
				if kind == "all" then
					removed = ThemeStore.ResetAll(state)
				else
					removed = ThemeStore.ResetAppearance(state)
				end
				resetPending = nil
				headerStatus, pendingStatus = nil, nil
				notify("Reset", "Appearance reset to Default (" .. tostring(removed) .. " custom theme(s) removed).", "Info")
				refreshInterface()
			end, theme.Danger or theme.Text)
			button(confirm, "CancelReset", "Cancel", UDim2.new(0.5, -6, 0, 28), UDim2.new(0.5, 3, 1, -38), function()
				resetPending = nil
				build()
			end)
		end

		container.Size = UDim2.new(1, -4, 0, total)
	end

	build()
	return order + 1
end

return Editor
