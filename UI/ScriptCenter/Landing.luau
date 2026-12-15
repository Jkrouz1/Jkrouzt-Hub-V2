-- UI/ScriptCenter/Landing: the Script Center entrance. One fixed page, three columns: Gallery (left), Library (middle),
-- Search (right). Each column shows a small live preview and one Open action; nothing here needs scrolling.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Glyphs = ctx.Require("UI/ScriptCenter/Glyphs")
local Widgets = ctx.Require("UI/ScriptCenter/Widgets")
local Search = ctx.Require("UI/ScriptCenter/Search")
local Data = ctx.Require("UI/ScriptCenterData")
local create = Components.New
local C = Theme.Color
local A = Theme.Accent

local Landing = {}

local DESTINATIONS = {
	{ Key = "Gallery", Title = "Gallery", Desc = "Curated scripts from Jkrouzt, ready to run.", Button = "Open Gallery", Glyph = "sparkle", Route = "Gallery" },
	{ Key = "Library", Title = "Library", Desc = "Your saved scripts, organized in folders.", Button = "Open Library", Glyph = "folder", Route = "Library" },
	{ Key = "Search", Title = "Search", Desc = "Find scripts on ScriptBlox and save them.", Button = "Open Search", Glyph = "search", Route = "Search Scripts" },
}

local PREVIEW_ROWS = 3

-- A preview row: a small label on the left and an optional value on the right.
local function previewRow(parent, text, value, order)
	local row = create("Frame", { Name = "PreviewRow", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = order, Parent = parent })
	Theme.Label(row, text, { Size = UDim2.new(1, value and -26 or 0, 1, 0), Color = C.Muted, TextSize = 9, Truncate = true })
	if value then
		Theme.Label(row, value, { Size = UDim2.new(0, 24, 1, 0), Position = UDim2.new(1, -24, 0, 0), Color = C.Faint, TextSize = 9, Align = "Right" })
	end
	return row
end

local function previewRows(def, env)
	local rows = {}
	if def.Key == "Gallery" then
		for _, item in ipairs(Data.Gallery or {}) do
			rows[#rows + 1] = { tostring(item.Title or item.Name or "Untitled") }
			if #rows >= PREVIEW_ROWS then
				break
			end
		end
		local count = #(Data.Gallery or {})
		return rows, Widgets.Plural(count, "script", "scripts")
	elseif def.Key == "Library" then
		local folders = env.store:Folders(false)
		for _, folder in ipairs(folders) do
			rows[#rows + 1] = { folder.Name, tostring(folder.Count) }
			if #rows >= PREVIEW_ROWS then
				break
			end
		end
		return rows, string.format("%s in %s", Widgets.Plural(env.store:TotalScripts(), "script", "scripts"), Widgets.Plural(#folders, "folder", "folders"))
	end
	return rows, "Powered by ScriptBlox.com"
end

local function buildColumn(container, def, env, index)
	local card = Theme.Card(container, { Name = "Destination_" .. def.Key, Size = UDim2.new(1 / 3, -6, 1, 0), Order = index, Clips = true })
	local function open()
		env.open(def.Route)
	end
	-- the whole card opens the destination; the controls on top keep their own behavior
	local hit = create("TextButton", { Name = "OpenCard", BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), AutoButtonColor = false, Parent = card })
	hit.Activated:Connect(open)

	local head = create("Frame", { Name = "Head", BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 10), Size = UDim2.new(1, -20, 0, 24), Parent = card })
	local chip = create("Frame", { Name = "Chip", BackgroundColor3 = A.Wash, BorderSizePixel = 0, Size = UDim2.fromOffset(24, 24), Parent = head })
	Components.Corner(7).Parent = chip
	Components.Stroke(A.Main, 0.7, 1).Parent = chip
	Glyphs.Make(def.Glyph, chip, 14, A.Main, { Position = UDim2.new(0.5, -7, 0.5, -7), ZIndex = 2 })
	Theme.Label(head, def.Title, { Position = UDim2.fromOffset(32, 0), Size = UDim2.new(1, -32, 1, 0), Font = Theme.Font.Bold, TextSize = 12, Truncate = true })

	local body = create("Frame", { Name = "Body", BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 42), Size = UDim2.new(1, -20, 1, -84), ClipsDescendants = true, Parent = card })
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	local desc = Theme.Label(body, def.Desc, { AutoY = true, Color = C.Muted, TextSize = 10, Order = 1, Name = "Desc" })
	local divider = Theme.Divider(body, 2)
	local previews = create("Frame", { Name = "Preview", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3, Parent = body })
	create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = previews })
	local rows, summary = previewRows(def, env)
	local quick
	if def.Key == "Search" then
		quick = Theme.Input(previews, { Name = "QuickSearch", Size = UDim2.new(1, 0, 0, 26), Placeholder = "Search scripts…", Text = env.session.Query or "", Order = 1 })
		quick.FocusLost:Connect(function(enter)
			if enter and quick.Text:gsub("%s+", "") ~= "" then
				Search.Start(env, quick.Text)
			end
		end)
	else
		for position, row in ipairs(rows) do
			previewRow(previews, row[1], row[2], position)
		end
		if #rows == 0 then
			Theme.Label(previews, def.Key == "Gallery" and "Nothing curated yet." or "No folders yet.", { Color = C.Faint, TextSize = 9, Order = 1 })
		end
	end
	local stat = Theme.Label(previews, summary, { Color = C.Faint, TextSize = 9, Order = 20, Name = "Summary" })

	local action = Theme.Button(card, def.Button, { Style = "primary", Size = UDim2.new(1, -20, 0, 28), Position = UDim2.new(0, 10, 1, -38), Name = "Open" .. def.Key, ZIndex = 3 }, open)

	-- fit the content to the card: drop the long text first, then the preview, so nothing ever overflows
	Theme.OnSize(card, function(width, height)
		desc.Visible = width >= 150 and height >= 150
		divider.Visible = width >= 120 and height >= 120
		previews.Visible = height >= 120
		stat.Visible = height >= 140
		if quick then
			quick.Visible = width >= 120
		end
		for _, child in ipairs(previews:GetChildren()) do
			if child.Name == "PreviewRow" then
				child.Visible = width >= 110 and height >= 190
			end
		end
	end)
	return card
end

function Landing.Render(stage, env)
	local page = Widgets.Page(stage)
	Theme.Section(page.Top, "Script Center", { Description = "Gallery, Library and Search in one place.", Order = 1, Name = "LandingHead" })

	local columns = create("Frame", { Name = "ScriptCenterDestinations", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = page.Fill })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = columns })
	for index, def in ipairs(DESTINATIONS) do
		buildColumn(columns, def, env, index)
	end

	local note = Theme.Label(page.Bottom, "Scripts from ScriptBlox are third-party content. Inspect the source before you run anything.", { Size = UDim2.new(1, 0, 0, 24), Color = C.Faint, TextSize = 9, Wrap = true, Align = "Center", Order = 1 })
end

return Landing
