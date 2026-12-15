-- UI/SettingsPanel: shared settings experience used by Classic, Modern, Mobile and Desktop (the Desktop style shows it in a slide-in drawer).
-- Executor-side webhook requests only; no endpoint is configured by default.
local ctx = ...
local Components = ctx.Require("UI/Components")
local ThemeStore = ctx.Require("Core/ThemeStore")
local Url = ctx.Require("Core/Security/Url")
local ThemeEditor = ctx.Require("UI/ThemeEditor")
local EffectsPanel = ctx.Require("UI/EffectsPanel")
local SecurityPanel = ctx.Require("UI/SecurityPanel")
local GameRiskPanel = ctx.Require("UI/GameRiskPanel")
local AwarenessPanel = ctx.Require("UI/AwarenessPanel")
local Navigation = ctx.Require("Core/Navigation")
local DeviceProfile = ctx.Require("Core/DeviceProfile")
local SettingsGroups = ctx.Require("UI/SettingsGroups")
local Panel = {}

local function text(parent, value, size, position, color, fontSize, wrap)
	return Components.Label({ Parent = parent, Text = value, Size = size, Position = position, TextColor3 = color, TextSize = fontSize or 11, TextWrapped = wrap == true, TextYAlignment = Enum.TextYAlignment.Top })
end

local function card(parent, name, height, theme)
	return Components.Card(parent, { Name = name, Size = UDim2.new(1, -4, 0, height), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
end

local function heading(parent, title, description, order, theme)
	local section = Components.Section(parent, { Title = title, Description = description, Size = UDim2.new(1, -4, 0, 42) })
	section.LayoutOrder = order
	return section
end

local function action(parent, scope, name, caption, order, theme, callback)
	local button = Components.Button({ Name = name, Size = UDim2.new(1, -4, 0, 38), Text = caption, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface3 or theme.Surface, CornerRadius = 5, Parent = parent }, callback, scope)
	button.LayoutOrder = order
	return button
end

local function note(parent, name, body, order, theme, height)
	local c = card(parent, name, height or 70, theme); c.LayoutOrder = order
	text(c, name:upper(), UDim2.new(1,-24,0,17), UDim2.fromOffset(12,9), theme.Text, 10)
	text(c, body, UDim2.new(1,-24,1,-30), UDim2.fromOffset(12,29), theme.Muted, 9, true)
	return c
end

local function requestFunction(jk)
	local cap = jk.Capabilities and jk.Capabilities:Get("HTTP")
	if not cap or not cap:IsAvailable() or not cap:Has("request") then return nil, "Executor HTTP request capability is unavailable." end
	return function(options) local ok, response = cap:Invoke("Request", options); if not ok then error(response, 0) end; return response end
end

-- Strict check (parsed host and path, not a substring match): https, discord.com/discordapp.com, /api/webhooks/<id>/<token>.
-- A plain ?wait=/?thread_id= query is tolerated; anything else (look-alike hosts, credentials, extra paths) is rejected.
local function safeUrl(value)
	return type(value) == "string" and #value <= 300 and Url.ParseWebhook(value, { AllowQuery = true }) ~= nil
end

function Panel.Render(parent, jk, theme, scope)
	local groups = setmetatable({}, { __mode = "k" })
	local activeGroup = "General"
	local function mark(instance, group)
		if instance then groups[instance] = group or activeGroup end
		return instance
	end
	local categoryBar
	local function applyGroup(selected)
		SettingsGroups.Apply(parent:GetChildren(), selected, groups, categoryBar)
	end
	categoryBar = Components.New("ScrollingFrame", {
		Name = "SettingsCategories", Size = UDim2.new(1, -4, 0, 50), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = theme.Faint or theme.Muted,
		ScrollBarImageTransparency = 0.25, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X, ScrollingDirection = Enum.ScrollingDirection.X,
		LayoutOrder = 0, Parent = parent,
	}, {
		Components.New("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 4) }),
		Components.New("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center }),
	})
	local selectedGroup = "General"
	local categoryButtons = {}
	local function selectGroup(name)
		selectedGroup = name
		applyGroup(name)
		for group, button in pairs(categoryButtons) do
			button.BackgroundColor3 = group == name and (theme.AccentWash or theme.Surface3 or theme.Surface) or (theme.Surface2 or theme.Surface)
			button.TextColor3 = group == name and (theme.Accent or theme.Text) or (theme.Muted or theme.Text)
		end
	end
	for index, group in ipairs(SettingsGroups.List) do
		local button = Components.Button({
			Name = "SettingsCategory_" .. group, Size = UDim2.fromOffset(group == "Notifications" and 104 or 88, 44), Text = group,
			TextSize = 11, TextColor3 = theme.Muted or theme.Text,
			BackgroundColor3 = theme.Surface2 or theme.Surface, CornerRadius = 7, LayoutOrder = index,
			Parent = categoryBar,
		}, function() selectGroup(group) end, scope)
		categoryButtons[group] = button
	end
	local order = 1
	local ranges = {}
	heading(parent, "GENERAL", "Shared preferences persist across every UI style.", order, theme); order += 1
	local general = card(parent, "GeneralPreferences", 88, theme); general.LayoutOrder = order; order += 1
	text(general, "Save settings", UDim2.new(1,-90,0,18), UDim2.fromOffset(12,12), theme.Text, 11)
	text(general, "Persist UI and plugin preferences to Jkrouzt/settings.json when filesystem support is available.", UDim2.new(1,-24,0,42), UDim2.fromOffset(12,34), theme.Muted, 9, true)
	local prefixCard = card(parent, "AdminPrefixSettings", 104, theme); prefixCard.LayoutOrder = order; order += 1
	text(prefixCard, "ADMIN COMMAND PREFIX", UDim2.new(1,-24,0,17), UDim2.fromOffset(12,8), theme.Text, 10)
	text(prefixCard, "1–3 punctuation characters. Applies to the Command Center, floating bar and chat.", UDim2.new(1,-24,0,24), UDim2.fromOffset(12,25), theme.Muted, 9, true)
	local prefixInput = Instance.new("TextBox")
	prefixInput.Name = "AdminCommandPrefix"; prefixInput.Size = UDim2.new(0, 90, 0, 28); prefixInput.Position = UDim2.fromOffset(12,64)
	prefixInput.BackgroundColor3 = theme.Surface or theme.Background; prefixInput.TextColor3 = theme.Text; prefixInput.PlaceholderColor3 = theme.Muted
	prefixInput.PlaceholderText = ";"; prefixInput.Text = tostring(jk.State:Get("settings.admin.prefix") or (jk.Admin and jk.Admin.Prefix) or ";")
	prefixInput.TextSize = 11; prefixInput.Font = Components.Font.Regular; prefixInput.ClearTextOnFocus = false; prefixInput.TextXAlignment = Enum.TextXAlignment.Center
	prefixInput.Parent = prefixCard; Components.Corner(5).Parent = prefixInput; Components.Stroke(theme.Border, 0.55, 1).Parent = prefixInput
	local savePrefix = Components.Button({ Name = "SaveAdminPrefix", Size = UDim2.fromOffset(92, 28), Position = UDim2.fromOffset(112,64), Text = "Save prefix", TextSize = 9, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface3 or theme.Surface, CornerRadius = 5, Parent = prefixCard }, function()
		local value = prefixInput.Text:match("^%s*(.-)%s*$") or ""
		local admin = jk.Admin
		if admin and type(admin.SetPrefix) == "function" then
			local ok, result = admin:SetPrefix(value)
			if not ok then
				if jk.UI and jk.UI.Notify then jk.UI:Notify("Admin Prefix", tostring(result), "Warning", 5) end
				return
			end
			prefixInput.Text = result
		else
			if #value < 1 or #value > 3 or not value:match("^[%p]+$") then
				if jk.UI and jk.UI.Notify then jk.UI:Notify("Admin Prefix", "Use 1–3 punctuation characters, without spaces or letters.", "Warning", 5) end
				return
			end
			jk.State:Set("settings.admin.prefix", value)
		end
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Admin Prefix", "Prefix saved: " .. value, "Success", 4) end
	end, scope)
	local reset = action(parent, scope, "ResetSettings", "Reset saved preferences", order, theme, function()
		for _, key in ipairs({"settings.ui.scale", "settings.ui.desktopScale", "settings.ui.startVisible", "settings.ui.style", "settings.notifications.suppressed", "settings.webhooks.enabled", "settings.webhooks.url", "settings.webhooks.events.pluginErrors", "settings.webhooks.events.diagnostics"}) do jk.State:Set(key, nil) end
		local defaultPrefix = tostring((jk.Config.Admin and jk.Config.Admin.Prefix) or ";")
		if jk.Admin and type(jk.Admin.SetPrefix) == "function" then
			jk.Admin:SetPrefix(defaultPrefix)
		else
			jk.State:Set("settings.admin.prefix", nil)
		end
		jk.State:Set("settings.plugins", {})
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Settings", "Saved preferences reset where supported. Re-execute to apply startup defaults.", "Info", 5) end
	end); order += 1
	ranges.General = { 1, order - 1 }

	local notificationsStart = order
	heading(parent, "NOTIFICATIONS", "Restore notification categories hidden with Never show again.", order, theme); order += 1
	local notificationCard = card(parent, "NotificationPreferences", 112, theme); notificationCard.LayoutOrder = order; order += 1
	text(notificationCard, "SUPPRESSED CATEGORIES", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 8), theme.Text, 10)
	local suppressedSummary = text(notificationCard, "No notification categories are suppressed.", UDim2.new(1, -24, 0, 40), UDim2.fromOffset(12, 28), theme.Muted, 9, true)
	local function suppressedEntries()
		local current = jk.State:Get("settings.notifications.suppressed")
		local entries = {}
		if type(current) == "table" then
			for key, value in pairs(current) do
				if value == true then
					local label = tostring(key):gsub("^category_", ""):gsub("_", " ")
					entries[#entries + 1] = label
				end
			end
		end
		table.sort(entries)
		return entries
	end
	local function refreshSuppressedSummary()
		local entries = suppressedEntries()
		if #entries == 0 then
			suppressedSummary.Text = "No notification categories are suppressed."
		else
			local shown = {}
			for index = 1, math.min(#entries, 4) do shown[#shown + 1] = entries[index] end
			local suffix = #entries > #shown and (" + " .. tostring(#entries - #shown) .. " more") or ""
			suppressedSummary.Text = string.format("%d category(s): %s%s", #entries, table.concat(shown, ", "), suffix)
		end
	end
	refreshSuppressedSummary()
	if scope and scope.Subscribe then scope:Subscribe(jk.State, "settings.notifications.suppressed", refreshSuppressedSummary) end
	local restoreNotifications = Components.Button({ Name = "RestoreSuppressedNotifications", Size = UDim2.fromOffset(190, 28), Position = UDim2.fromOffset(12, 76), Text = "RESTORE SUPPRESSED", TextSize = 9, TextColor3 = theme.Text, BackgroundColor3 = theme.Surface3 or theme.Surface, CornerRadius = 5, Parent = notificationCard }, function()
		local entries = suppressedEntries()
		if #entries == 0 then
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Notifications", "There are no suppressed categories to restore.", "Info", 4) end
			return
		end
		jk.State:Set("settings.notifications.suppressed", {})
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Notifications", string.format("Restored %d notification category(s).", #entries), "Success", 4) end
	end, scope)
	ranges.Notifications = { notificationsStart, order - 1 }

	local appearanceStart = order
	heading(parent, "APPEARANCE", "Switch renderers without restarting the runtime.", order, theme); order += 1
	local styles = (jk.UI and jk.UI.GetStyles and jk.UI:GetStyles()) or {"Modern", "Classic", "Mobile", "Desktop"}
	table.sort(styles)
	local deviceProfile = DeviceProfile.Detect(jk.Services and jk.Services.UserInputService)
	for _, styleName in ipairs(styles) do
		local current = jk.UI and jk.UI.GetStyle and jk.UI:GetStyle() == styleName
		local caption = (current and "•  CURRENT: " or "    Switch to ") .. styleName
		local armed = false
		local b
		b = action(parent, scope, "Style_" .. styleName, caption, order, theme, function()
			-- Desktop is a keyboard-and-mouse layout: on a touch-only device the first tap asks, the second tap switches.
			if not current and not armed and DeviceProfile.ShouldWarn(deviceProfile, styleName) then
				armed = true
				b.Text = "    Made for PC. Tap again to switch anyway"
				b.TextColor3 = theme.Warning or theme.Accent
				task.delay(4, function()
					if armed and b.Parent then armed = false; b.Text = caption; b.TextColor3 = theme.Text end
				end)
				return
			end
			armed = false
			if jk.UI and jk.UI.SetStyle then local ok, err = jk.UI:SetStyle(styleName); if not ok then jk.Log:Warn("Settings", "style switch failed: %s", tostring(err)) end end
		end); b.TextColor3 = current and theme.Accent or theme.Text; order += 1
	end


	heading(parent, "THEME", "Choose one of nine built-in color themes, or create your own below. The selection is saved and applied across all UI styles.", order, theme); order += 1
	local themeNames = {"Default", "Red", "Purple", "Gold", "Yellow", "Green", "Pink", "White", "Noir"}
	local currentTheme = tostring(jk.State:Get("settings.ui.theme") or "Default")
	local activeThemeLabel = ThemeStore.DisplayName(jk.State)
	local themeCard = card(parent, "ThemeSelection", 160, theme); themeCard.LayoutOrder = order; order += 1
	text(themeCard, "ACTIVE THEME", UDim2.new(1,-24,0,17), UDim2.fromOffset(12,8), theme.Text, 10)
	text(themeCard, activeThemeLabel .. (string.sub(currentTheme, 1, 7) == "custom:" and "  ·  custom" or "") .. "  ·  applies to every UI style", UDim2.new(1,-24,0,18), UDim2.fromOffset(12,27), theme.Muted, 9, true)
	local swatches = {Default={"#171B25","#749FFF"},Red={"#1E1E27","#DF0139"},Purple={"#1E202C","#60519B"},Gold={"#19171B","#D29F22"},Yellow={"#192230","#FFCD00"},Green={"#272C1A","#9FD700"},Pink={"#241A22","#E5A9BF"},White={"#FCFBF8","#C79A42"},Noir={"#232526","#A8AAAC"}}
	for index, name in ipairs(themeNames) do
		local rowIndex = math.floor((index-1)/3); local colIndex = (index-1)%3
		local swatch = swatches[name]
		local button = Components.Button({Name="Theme_"..name, Size=UDim2.new(1/3,-8,0,31), Position=UDim2.new(colIndex/3, 4, 0, 52+rowIndex*34), Text=(name==currentTheme and "• " or "")..name, TextSize=9, TextColor3=name==currentTheme and theme.Accent or theme.Text, BackgroundColor3=theme.Surface3 or theme.Surface, CornerRadius=5, Parent=themeCard}, function()
			jk.State:Set("settings.ui.theme", name)
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Appearance", "Theme set to "..name..". Rebuilding the current interface...", "Info", 4) end
			if jk.UI and jk.UI.Regenerate then local ok, err = jk.UI:Regenerate(jk.UI:GetStyle()); if not ok then jk.Log:Warn("Settings", "theme refresh failed: %s", tostring(err)) end end
		end, scope)
		button.Position = UDim2.new(colIndex/3, 4, 0, 52+rowIndex*34)
		button.Size = UDim2.new(1/3,-8,0,31)
		button.TextColor3 = name==currentTheme and theme.Accent or theme.Text
	end

	order = ThemeEditor.Render(parent, jk, theme, scope, order)
	order = EffectsPanel.Render(parent, jk, theme, scope, order)
	ranges.Appearance = { appearanceStart, order - 1 }
	local securityStart = order
	order = SecurityPanel.Render(parent, jk, theme, scope, order)
	order = GameRiskPanel.Render(parent, jk, theme, scope, order)
	order = AwarenessPanel.Render(parent, jk, theme, scope, order)
	ranges.Security = { securityStart, order - 1 }

	local navigationStart = order
	heading(parent, "TABS & SECTIONS", "Choose which pages appear in navigation and restore the recommended defaults.", order, theme); order += 1
	local advancedSectionsEnabled = Navigation.AdvancedMode(jk.State)
	local navModel = jk.Nav and jk.Nav(jk.UI and jk.UI:GetStyle() or nil)
	local navEntries = navModel and navModel.Entries or {}
	local standardEntries, advancedEntries = {}, {}
	for _, entry in ipairs(navEntries) do
		if Navigation.IsAdvancedOnly(entry.Id) then
			if advancedSectionsEnabled then advancedEntries[#advancedEntries + 1] = entry end
		else
			standardEntries[#standardEntries + 1] = entry
		end
	end
	local displayedIds = {}
	for _, entry in ipairs(standardEntries) do displayedIds[#displayedIds + 1] = entry.Id end
	for _, entry in ipairs(advancedEntries) do displayedIds[#displayedIds + 1] = entry.Id end
	action(parent, scope, "AdvancedSectionVisibility", "Advanced visibility controls: " .. (advancedSectionsEnabled and "ON" or "OFF"), order, theme, function()
		local nextValue = not Navigation.AdvancedMode(jk.State)
		Navigation.SetAdvancedMode(jk.State, nextValue)
		if jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
	end); order += 1
	if advancedSectionsEnabled then
		note(parent, "Advanced sections enabled", "Engineering and diagnostic pages are now listed below. Their individual visibility choices are retained when advanced mode is turned off.", order, theme, 58)
	else
		note(parent, "Engineering pages hidden", "Console, System diagnostics, Controls Lab, and Controls gallery stay out of navigation. Enable Advanced visibility controls to manage them.", order, theme, 58)
	end
	order += 1
	action(parent, scope, "RestoreNavigation", "Restore recommended visibility and order", order, theme, function()
		Navigation.RestoreAll(jk.State)
		if jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
	end); order += 1
	local function renderNavigationEntry(entry)
		local origin = entry.Origin or (entry.Owner == "builtin" and "Built-in" or "Plugin")
		local supportedStyles = {}
		if entry.Record and entry.Record.Def and type(entry.Record.Def.Styles) == "table" then
			for style, supported in pairs(entry.Record.Def.Styles) do if supported then supportedStyles[#supportedStyles + 1] = style end end
			table.sort(supportedStyles)
		end
		local status = entry.State .. (entry.HiddenBy and (" · " .. entry.HiddenBy) or "") .. (entry.Reason and (" · " .. tostring(entry.Reason)) or "")
		status ..= " · styles: " .. (#supportedStyles > 0 and table.concat(supportedStyles, ", ") or "all")
		if not entry.Supported then status ..= " · unsupported in this style" end
		local row = note(parent, origin .. " · " .. entry.Name, status .. (entry.Description ~= "" and ("\n" .. entry.Description) or ""), order, theme, 68); row.Name = "Section_" .. entry.Id; order += 1
		local visibleButton = Components.Button({ Name = "Visibility_" .. entry.Id, Size = UDim2.new(0, 70, 0, 24), Position = UDim2.new(1, -158, 0, 5), Text = entry.Pinned and "Pinned" or (entry.Visible and "Hide" or "Show"), TextSize = 9, Enabled = not entry.Pinned, Parent = row }, function()
			local ok, reason = Navigation.SetVisible(jk.State, entry.Id, not entry.Visible)
			if not ok and jk.UI and jk.UI.Notify then jk.UI:Notify("Navigation", tostring(reason), "Warning", 4) end
			if ok and jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
		end, scope)
		visibleButton.Position = UDim2.new(1, -158, 0, 5)
		local moveUp = Components.Button({ Name = "MoveUp_" .. entry.Id, Size = UDim2.new(0, 28, 0, 24), Position = UDim2.new(1, -80, 0, 5), Text = "UP", TextSize = 9, Enabled = not entry.Pinned, Parent = row }, function()
			Navigation.Move(jk.State, displayedIds, entry.Id, -1)
			if jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
		end, scope)
		moveUp.Position = UDim2.new(1, -80, 0, 5)
		local moveDown = Components.Button({ Name = "MoveDown_" .. entry.Id, Size = UDim2.new(0, 28, 0, 24), Position = UDim2.new(1, -46, 0, 5), Text = "DN", TextSize = 9, Enabled = not entry.Pinned, Parent = row }, function()
			Navigation.Move(jk.State, displayedIds, entry.Id, 1)
			if jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
		end, scope)
		moveDown.Position = UDim2.new(1, -46, 0, 5)
	end
	for _, entry in ipairs(standardEntries) do renderNavigationEntry(entry) end
	if advancedSectionsEnabled and #advancedEntries > 0 then
		heading(parent, "ADVANCED / ENGINEERING SECTIONS", "These pages are hidden from navigation unless Advanced visibility controls are enabled.", order, theme); order += 1
		for _, entry in ipairs(advancedEntries) do renderNavigationEntry(entry) end
	end
	ranges.Navigation = { navigationStart, order - 1 }
	local pluginsStart = order
	if jk.PluginSettings then
		heading(parent, "PLUGIN SAVED DATA", "Plugin settings remain after unload or removal. Clear is permanent and requires a second press.", order, theme); order += 1
		for _, saved in ipairs(jk.PluginSettings:Saved()) do
			local armed = false
			local clearButton
			clearButton = action(parent, scope, "ClearPluginData_" .. saved.Namespace, saved.Namespace .. " · " .. tostring(saved.Keys) .. " saved values · Clear", order, theme, function()
				if not armed then armed = true; clearButton.Text = "Confirm clear " .. saved.Namespace; return end
				jk.PluginSettings:Clear(saved.Namespace)
				clearButton.Text = "Cleared " .. saved.Namespace
			end); order += 1
		end
	end
	for _, plugin in ipairs(jk.Plugins and jk.Plugins:List() or {}) do
		local hasPreset = false
		for _, record in ipairs(jk.Sections and jk.Sections:List() or {}) do
			if record.Owner == "plugin:" .. plugin.Name and record.Def and record.Def.Preset then hasPreset = true end
		end
		if hasPreset and jk.PluginUI then
			local enabled = jk.PluginUI:GetPreset(plugin.Name)
			action(parent, scope, "PluginPreset_" .. plugin.Name, (enabled and "Disable" or "Use") .. " " .. plugin.Name .. " page look", order, theme, function()
				jk.PluginUI:SetPreset(plugin.Name, not enabled)
				if jk.UI and jk.UI.Regenerate then jk.UI:Regenerate(jk.UI:GetStyle()) end
			end); order += 1
		end
	end
	ranges.Plugins = { pluginsStart, order - 1 }


	local aboutStart = order
	local pluginOverviewStart = order
	heading(parent, "PLUGINS", "Trusted local Luau extensions · Jkrouzt Plugin UI API v2.", order, theme); order += 1
	local pluginManager = jk.Plugins
	local loaded = pluginManager and pluginManager:List() or {}
	if #loaded == 0 then note(parent, "No plugins loaded", "Place trusted plugin files in Jkrouzt/Plugins/ and use ;plugin load <name> or ;plugin install <name>.", order, theme, 70); order += 1
	else
		for _, plugin in ipairs(loaded) do
			note(parent, plugin.Name .. " · v" .. plugin.Version, plugin.Description .. "\nStatus: " .. plugin.Status .. " · Commands: " .. tostring(plugin.CommandCount), order, theme, 76); order += 1
			local unload = action(parent, scope, "Unload_" .. plugin.Name, "Unload " .. plugin.Name, order, theme, function()
				local ok, reason = pluginManager:Unload(plugin.Name); if not ok then jk.Log:Warn("Settings", "%s", tostring(reason)) end
				if jk.UI and jk.UI.Notify then jk.UI:Notify("Plugins", tostring(reason), ok and "Success" or "Warn", 4) end
			end); order += 1
		end
	end
	action(parent, scope, "PluginHelp", "Plugin command help: ;plugin list / install / load / unload / remove", order, theme, function()
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Plugin Manager", "Use ;plugin list, ;plugin install <name>, ;plugin load <name>, ;plugin unload <name>, or ;plugin remove <name>.", "Info", 7) end
	end); order += 1
	local pluginOverviewEnd = order - 1

	heading(parent, "WEBHOOKS", "Optional executor-side Discord webhook. Disabled and unconfigured by default.", order, theme); order += 1
	local webhookCard = card(parent, "WebhookSettings", 132, theme); webhookCard.LayoutOrder = order; order += 1
	text(webhookCard, "Discord webhook URL", UDim2.new(1,-24,0,17), UDim2.fromOffset(12,8), theme.Text, 10)
	local input = Instance.new("TextBox")
	input.Name = "WebhookUrl"; input.Size = UDim2.new(1,-24,0,30); input.Position = UDim2.fromOffset(12,29)
	input.BackgroundColor3 = theme.Surface or theme.Background; input.TextColor3 = theme.Text; input.PlaceholderColor3 = theme.Muted
	input.PlaceholderText = "Paste your Discord webhook URL (optional)"; input.Text = tostring(jk.State:Get("settings.webhooks.url") or "")
	input.TextSize = 10; input.Font = Components.Font.Regular; input.ClearTextOnFocus = false; input.TextXAlignment = Enum.TextXAlignment.Left
	input.Parent = webhookCard; Components.Corner(5).Parent = input; Components.Stroke(theme.Border, 0.55, 1).Parent = input
	local hint = text(webhookCard, "URL is sensitive. It is never printed in diagnostics. Save it only on a device you trust.", UDim2.new(1,-24,0,34), UDim2.fromOffset(12,66), theme.Muted, 9, true)
	action(parent, scope, "ToggleWebhook", "Webhook delivery: " .. (jk.State:Get("settings.webhooks.enabled") == true and "ENABLED" or "DISABLED"), order, theme, function()
		local enabled = jk.State:Get("settings.webhooks.enabled") == true
		jk.State:Set("settings.webhooks.enabled", not enabled)
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", "Delivery " .. (not enabled and "enabled" or "disabled") .. ".", "Info", 4) end
	end); order += 1
	local save = action(parent, scope, "SaveWebhook", "Save webhook URL", order, theme, function()
		local url = input.Text:gsub("^%s+", ""):gsub("%s+$", "")
		if url ~= "" and not safeUrl(url) then
			if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", "That does not look like a Discord webhook URL. Nothing was saved.", "Warn", 5) end
			return
		end
		jk.State:Set("settings.webhooks.url", url)
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", url == "" and "Webhook URL cleared." or "Webhook URL saved locally.", "Success", 4) end
	end); order += 1
	action(parent, scope, "TestWebhook", "Send test message", order, theme, function()
		local url = tostring(jk.State:Get("settings.webhooks.url") or "")
		if not safeUrl(url) then if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", "Save a valid Discord webhook URL first.", "Warn", 4) end; return end
		local send, reason = requestFunction(jk)
		if not send then if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", reason, "Warn", 4) end; return end
		local http = jk.Services and jk.Services:Get("HttpService")
		if not http then return end
		local encoded, body = pcall(function() return http:JSONEncode({content="Jkrouzt Hub webhook test. No diagnostic data attached."}) end)
		if not encoded then return end
		local ok, response = pcall(send, {Url=url, Method="POST", Headers={ ["Content-Type"]="application/json" }, Body=body})
		local responseOk = ok and type(response)=="table" and (response.Success == true or (type(response.StatusCode)=="number" and response.StatusCode >= 200 and response.StatusCode < 300))
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Webhook", responseOk and "Test message sent." or "Request failed or was rejected. Check executor HTTP support and webhook configuration.", responseOk and "Success" or "Warn", 5) end
		if not responseOk then jk.Log:Warn("Webhook", "test request failed (URL redacted; transport=%s)", tostring(ok)) end
	end); order += 1

	heading(parent, "DIAGNOSTICS", "Local troubleshooting without exposing webhook secrets.", order, theme); order += 1
	action(parent, scope, "DiagnosticsSummary", "Show runtime summary", order, theme, function()
		local capabilities = jk.Capabilities and jk.Capabilities:Report() or {}
		local lines = {"Version: " .. tostring(jk.Config.Version), "Style: " .. tostring(jk.UI and jk.UI.GetStyle and jk.UI:GetStyle() or "unknown"), "Loaded plugins: " .. tostring(#(jk.Plugins and jk.Plugins:List() or {})), "Webhook URL: " .. (tostring(jk.State:Get("settings.webhooks.url") or "") ~= "" and "configured (redacted)" or "not configured")}
		for _, capability in ipairs(capabilities) do lines[#lines+1] = tostring(capability.Name) .. ": " .. (capability.Available and "available" or "unavailable") end
		if jk.UI and jk.UI.Notify then jk.UI:Notify("Diagnostics", table.concat(lines, "\n"), "Info", 8) end
		jk.Log:Info("Diagnostics", "runtime summary requested; webhook URL redacted")
	end); order += 1

	heading(parent, "ABOUT & CREATOR", "A personal project built through curiosity, experimentation, and AI-assisted development.", order, theme); order += 1
	note(parent, "Creator note", "Jkrouzt Hub is individually directed, arranged, and maintained under the Jkrouzt name. It is made for fun, curiosity, and learning. It is not a live service; immediate responses, continuous maintenance, or regular updates are not guaranteed.", order, theme, 100); order += 1
	note(parent, "Acknowledgments", "AI tools assisted parts of development. The project direction, integration choices, and maintenance are managed by the creator. Community contributions should retain their own attribution.", order, theme, 82); order += 1

	note(parent, "GitHub project", "Source, releases and updates: https://github.com/Jkrouz1/Jkrouzt-Hub-V2. Jkrouzt Hub V2 is maintained as a static, flexible project; there is no community Discord server.", order, theme, 76); order += 1

	heading(parent, "LICENSE & CHANGELOG", "Keep the license notice and creator attribution with redistributed copies.", order, theme); order += 1
	note(parent, "License", "MIT License with a project attribution notice: retain the copyright/license text and credit Jkrouzt Hub as the original project when redistributing substantial copies or derivative bundles. This attribution notice is an additional project condition; see LICENSE for the exact terms.", order, theme, 100); order += 1
	note(parent, "Project status", "Current project version: V2.24.5. Use the GitHub repository for source and release updates.", order, theme, 72)
	ranges.Plugins = { ranges.Plugins, { pluginOverviewStart, pluginOverviewEnd } }
	ranges.About = { pluginOverviewEnd + 1, order }
	for child, group in pairs(SettingsGroups.Assign(parent:GetChildren(), categoryBar, ranges)) do
		mark(child, group)
	end
	selectGroup(selectedGroup)
end

return Panel
