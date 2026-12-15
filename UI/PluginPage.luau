-- Shared renderer for plugin-contributed pages. Each style supplies its normal content host,
-- lifecycle scope and current theme; controls use the same factory as built-in feature rows.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Controls = ctx.Require("UI/Controls")
local Lifecycle = ctx.Require("Core/Lifecycle")

local PluginPage = {}

local function report(jk, id, reason)
	if jk.Awareness then pcall(function() jk.Awareness:Post("plugins", "render:" .. tostring(id), "Plugin page failed", "A plugin page could not render (" .. tostring(reason) .. "). Review or unload the plugin in Settings > Plugins.", "Warning") end) end
end

local function fail(parent, theme, message)
	Components.Section(parent, { Title = "PLUGIN PAGE UNAVAILABLE", Description = tostring(message), Size = UDim2.new(1, -4, 0, 58) })
end

function PluginPage.Render(parent, jk, theme, scope, id)
	local model = jk.PluginUI and jk.PluginUI:GetPageModel(id)
	if not model then return fail(parent, theme, "The plugin section has no active page model.") end
	if model.Mode == "custom" then
		local record = jk.Sections and jk.Sections:Get(id)
		if not record or type(record.Def.Render) ~= "function" then return fail(parent, theme, "Custom page renderer is unavailable.") end
		local owner = (record.Owner or ""):gsub("^plugin:", "")
		local customTheme = jk.PluginUI:ResolvePageTheme(owner, model)
		local previousTheme = Components.Theme
		if customTheme.Applied then
			local colors = {}; for key, hex in pairs(customTheme.Tokens) do colors[key] = jk.PluginUI._d.ToColor(hex) end
			Components.Theme = setmetatable(colors, { __index = previousTheme })
		end
		local childScope = Lifecycle.Scope.new("PluginPage/" .. id, jk.Log)
		if scope and type(scope.OnCleanup) == "function" then scope:OnCleanup(function() childScope:Destroy() end) end
		local ok, err = pcall(record.Def.Render, parent, { Scope = childScope, Theme = Components.Theme })
		Components.Theme = previousTheme
		if not ok then report(jk, id, err); jk.PluginUI:FailPage(id, err); return fail(parent, theme, "The plugin page raised an error. It has been disabled until the plugin is reloaded.") end
		if jk.Sections then jk.Sections:MarkRendered(id, scope) end
		return
	end
	local owner = (jk.Sections:Get(id).Owner or ""):gsub("^plugin:", "")
	local pageTheme = jk.PluginUI:ResolvePageTheme(owner, model)
	local previousTheme = Components.Theme
	if pageTheme.Applied and jk.PluginUI._d and jk.PluginUI._d.ToColor then
		local colors = {}
		for key, hex in pairs(pageTheme.Tokens) do colors[key] = jk.PluginUI._d.ToColor(hex) end
		Components.Theme = setmetatable(colors, { __index = previousTheme })
	end
	local okPage, pageErr = pcall(function()
		Components.Section(parent, { Title = string.upper(model.Name), Description = "Plugin section", Size = UDim2.new(1, -4, 0, 42) })
		for index, item in ipairs(model.Items or {}) do
			local row = Components.Card(parent, { Name = "PluginItem_" .. item.Id, Size = UDim2.new(1, -4, 0, item.Kind == "Heading" and 38 or (item.Kind == "Label" and 48 or 58)), BackgroundColor3 = Components.Theme.Surface2 or Components.Theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
			row.LayoutOrder = index + 1
			local ui = table.clone(item.Control or {})
			ui.Name = "Plugin_" .. item.Id
			if item.Kind == "Label" or item.Kind == "Heading" then ui.Text = item.Text end
			if item.Stateful then
				ui.StatePath = item.Path
				ui.Value = item.Default
			end
			if item.Kind == "Button" then ui.OnClick = function(handle) if item.Invoke then item.Invoke(handle) end end end
			local title = item.Label or item.Text or ""
			local titleLabel = Components.Label({ Parent = row, Text = title, Size = UDim2.new(1, -16, 0, 16), Position = UDim2.fromOffset(8, 5), TextColor3 = Components.Theme.Text, TextSize = item.Kind == "Heading" and 11 or 9, Font = item.Kind == "Heading" and Components.Font.Bold or Components.Font.Medium, TextWrapped = true })
			local host = Components.New("Frame", { Name = "ControlHost", BackgroundTransparency = 1, Size = UDim2.new(1, -16, 0, 30), Position = UDim2.fromOffset(8, 24), Parent = row })
			if item.Kind == "Label" or item.Kind == "Heading" then titleLabel.Size = UDim2.new(1, -16, 1, -10)
			else
				ui.Label = item.Label
				local control = Controls.Render({ Info = { Name = item.Label, Description = item.Description, UI = ui }, UI = ui, Parent = host, Scope = scope, Jkrouzt = jk, Registry = jk.Modules, Available = true })
				control.Root.AnchorPoint = Vector2.new(1, 0)
				control.Root.Position = UDim2.new(1, 0, 0, 0)
			end
		end
	end)
	Components.Theme = previousTheme
	if not okPage then
		report(jk, id, pageErr)
		jk.PluginUI:FailPage(id, pageErr)
		fail(parent, theme, "The plugin page raised an error. The rest of the hub is still available.")
	else
		if jk.Sections then jk.Sections:MarkRendered(id, scope) end
	end
end

return PluginPage
