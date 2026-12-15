-- UI/ScriptCenter/Gallery: Jkrouzt's own curated scripts. Grid only, cards start at the upper-left, empty space is intentional.
-- Only entries in UI/ScriptCenterData.luau Gallery appear. Nothing is invented: no ratings, counts or placeholder scripts.
-- Every Run goes through jk.Security:Execute (Widgets.Run). Opening an item shows its details and source on the same page.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Widgets = ctx.Require("UI/ScriptCenter/Widgets")
local Data = ctx.Require("UI/ScriptCenterData")
local create = Components.New
local C = Theme.Color
local A = Theme.Accent

local Gallery = {}

local function isRunnable(item)
	return type(item.Source) == "string" and item.Source ~= ""
end

local function entryCard(grid, item, index, env)
	local session = env.session
	local card = Theme.Card(grid, { Name = "GalleryItem_" .. tostring(item.Id or index), Order = index, Clips = true })
	local thumb = Widgets.Thumb(card, env, { Title = item.Title, Path = item.ThumbnailPath, Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 70), Radius = 7, InitialSize = 22 })
	local text = create("Frame", { Name = "Text", BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 82), Size = UDim2.new(1, -16, 1, -116), ClipsDescendants = true, Parent = card })
	create("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = text })
	Theme.Label(text, string.upper(tostring(item.Category or "Script")), { Size = UDim2.new(1, 0, 0, 12), Font = Theme.Font.Bold, TextSize = 8, Color = A.Main, Truncate = true, Order = 1 })
	Theme.Label(text, tostring(item.Title or item.Name or "Untitled"), { Size = UDim2.new(1, 0, 0, 16), Font = Theme.Font.Bold, TextSize = 11, Truncate = true, Order = 2 })
	Theme.Label(text, tostring(item.Description or ""), { Size = UDim2.new(1, 0, 0, 24), Color = C.Muted, TextSize = 9, Wrap = true, Order = 3 })

	local runnable = isRunnable(item)
	local row = create("Frame", { Name = "Actions", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 8, 1, -8), Size = UDim2.new(1, -16, 0, 24), Parent = card })
	Theme.Button(row, runnable and "Run" or "No source", { Style = "primary", Size = UDim2.new(0.5, -3, 1, 0), Radius = 6, TextSize = 10, Enabled = runnable, Name = "RunGallery" }, function()
		Widgets.Run(env.jk, tostring(item.Title or "Gallery script"), item.Source, "Gallery: ", "Jkrouzt_Gallery")
	end)
	Theme.Button(row, "Details", { Style = "ghost", Size = UDim2.new(0.5, -3, 1, 0), Position = UDim2.new(0.5, 3, 0, 0), Radius = 6, TextSize = 10, Name = "DetailsGallery" }, function()
		session.GalleryItem = item.Id
		env.rerender()
	end)
	return card
end

local function detail(fill, env, item)
	local runnable = isRunnable(item)
	local facts = {}
	if item.Creator then
		facts[#facts + 1] = { "Creator", tostring(item.Creator) }
	end
	if item.Game then
		facts[#facts + 1] = { "Game", tostring(item.Game) }
	end
	local badges = {}
	if item.OriginLabel then
		badges[#badges + 1] = { tostring(item.OriginLabel), A.Main }
	end
	Widgets.Detail(fill, env, {
		Key = "gallery:" .. tostring(item.Id),
		Title = tostring(item.Title or item.Name or "Untitled"),
		Meta = tostring(item.Category or "Script"),
		ThumbPath = item.ThumbnailPath,
		Badges = badges,
		Description = item.Description,
		Facts = facts,
		Primary = { Text = runnable and "Run" or "No source", Enabled = runnable, OnClick = function()
			Widgets.Run(env.jk, tostring(item.Title or "Gallery script"), item.Source, "Gallery: ", "Jkrouzt_Gallery")
		end },
		Secondary = { { Text = "Copy source", Enabled = runnable, OnClick = function()
			Widgets.Copy(env.jk, item.Source, "Script Gallery")
		end } },
		Tabs = { { Id = "Source", Label = "Source", Build = function(panel)
			Widgets.SourceView(panel, {
				Title = "SOURCE · " .. tostring(item.Title or "Gallery script"),
				Source = item.Source,
				Warning = "Curated by Jkrouzt. Read it before you run it; Run still passes through the security gateway.",
				OnCopy = function()
					Widgets.Copy(env.jk, item.Source, "Script Gallery")
				end,
			})
		end } },
	})
end

function Gallery.Render(stage, env)
	local session = env.session
	local entries = Data.Gallery or {}
	local selected
	if session.GalleryItem then
		for _, item in ipairs(entries) do
			if item.Id == session.GalleryItem then
				selected = item
			end
		end
		if not selected then
			session.GalleryItem = nil
		end
	end

	local page = Widgets.Page(stage)
	local crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Gallery", OnClick = selected and function()
		session.GalleryItem = nil
		env.rerender()
	end or nil } }
	if selected then
		crumbs[#crumbs + 1] = { Text = tostring(selected.Title or selected.Name or "Script") }
	end
	Widgets.Header(page.Top, {
		Crumbs = crumbs,
		OnBack = function()
			if session.GalleryItem then
				session.GalleryItem = nil
				env.rerender()
			else
				env.back()
			end
		end,
		Extra = function(right)
			if not selected then
				Theme.Pill(right, Widgets.Plural(#entries, "script", "scripts"), A.Main, { Order = 1 })
			end
		end,
	})

	if selected then
		detail(page.Fill, env, selected)
		return
	end
	if #entries == 0 then
		Widgets.Empty(page.Fill, "No scripts yet", "Curated scripts from Jkrouzt will appear here.", { Fill = true })
		return
	end

	local scroll = Theme.Scroll(page.Fill, { Name = "ScriptGalleryScroll" })
	local holder = create("Frame", { Name = "ScriptGalleryGrid", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), Parent = scroll })
	local grid = create("UIGridLayout", {
		Name = "GalleryGridLayout",
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.fromOffset(150, 190),
		Parent = holder,
	})
	local function fit()
		holder.Size = UDim2.new(1, 0, 0, grid.AbsoluteContentSize.Y)
	end
	grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	Theme.OnWidth(holder, function(width)
		local columns = math.clamp(math.floor((width + 8) / 158), 2, 5)
		local cell = math.floor((width - 8 * (columns - 1)) / columns)
		grid.CellSize = UDim2.fromOffset(cell, 188)
		fit()
	end)
	for index, item in ipairs(entries) do
		entryCard(holder, item, index, env)
	end
end

return Gallery
