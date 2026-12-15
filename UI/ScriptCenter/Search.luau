-- UI/ScriptCenter/Search: discovery through ScriptBlox (third-party, untrusted). Grid and List draw the SAME session.Results
-- array, so switching presentation never changes the query, page, selection or results. Selecting a result opens its Overview:
-- a working detail page (thumbnail, description, badges, source, Run, Save, Copy) with previous/next result buttons.
-- Nothing here executes anything on its own: Run is a button that forwards to jk.Security:Execute (Widgets.Run).
-- Missing metadata is left out, never invented.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Glyphs = ctx.Require("UI/ScriptCenter/Glyphs")
local Widgets = ctx.Require("UI/ScriptCenter/Widgets")
local Data = ctx.Require("UI/ScriptCenterData")
local Icon = ctx.Require("UI/Icon")
local create = Components.New
local C = Theme.Color
local A = Theme.Accent

local Search = {}
local API = "https://scriptblox.com/api/script/search"
local REQUEST_TIMEOUT = 25

local MODES = {
	{ Id = "Grid", Label = "Grid", Glyph = "grid" },
	{ Id = "List", Label = "List", Glyph = "list" },
}

local FILTERS = {
	{ Name = "Key", Options = { "Any", "Has Key", "No Key" }, Map = { Any = "Any", ["Has Key"] = "Yes", ["No Key"] = "No" } },
	{ Name = "Verified", Options = { "Any", "Verified", "Unverified" }, Map = { Any = "Any", Verified = "Yes", Unverified = "No" } },
	{ Name = "Universal", Options = { "Any", "Universal", "Game-specific" }, Map = { Any = "Any", Universal = "Yes", ["Game-specific"] = "No" } },
	{ Name = "Patched", Options = { "Any", "Patched", "Not patched" }, Map = { Any = "Any", Patched = "Yes", ["Not patched"] = "No" } },
	{ Name = "Mode", Options = { "Any", "Free", "Paid" }, Map = { Any = "Any", Free = "Free", Paid = "Paid" } },
}
local SORTS = { "updatedAt", "createdAt", "views", "likeCount", "accuracy" }
local PARAMS = {
	Key = { "key", { Yes = "1", No = "0" } },
	Verified = { "verified", { Yes = "1", No = "0" } },
	Universal = { "universal", { Yes = "1", No = "0" } },
	Patched = { "patched", { Yes = "1", No = "0" } },
	Mode = { "mode", { Free = "free", Paid = "paid" } },
}

----------------------------------------------------------------------------- data
local function firstString(...)
	for position = 1, select("#", ...) do
		local value = select(position, ...)
		if type(value) == "string" and value:gsub("%s+", "") ~= "" then
			return value
		end
	end
	return nil
end

local function shorten(text, limit)
	if type(text) == "string" and #text > limit then
		return text:sub(1, limit - 1) .. "…"
	end
	return text
end

-- One ScriptBlox listing -> the fields the UI uses. A field the provider did not send stays nil.
local function normalize(item, index)
	local game = type(item.game) == "table" and item.game or nil
	local owner = item.owner
	local creator
	if type(owner) == "table" then
		creator = firstString(owner.username, owner.name)
	elseif type(owner) == "string" then
		creator = firstString(owner)
	end
	local gameName = item.isUniversal == true and "All Games" or (game and firstString(game.name)) or nil
	local candidates = {}
	if firstString(item.image) then
		candidates[#candidates + 1] = { Url = item.image }
	end
	if game and firstString(game.imageUrl) then
		candidates[#candidates + 1] = { Url = game.imageUrl }
	end
	if game and tonumber(game.gameId) then
		candidates[#candidates + 1] = { GameId = tonumber(game.gameId) }
	end
	local scriptType = type(item.scriptType) == "string" and item.scriptType:lower() or nil
	return {
		Id = tostring(item._id or item.slug or ("result_" .. tostring(index))),
		ProviderId = tostring(item._id or ""),
		Slug = tostring(item.slug or ""),
		Title = firstString(item.title) or "Untitled script",
		Game = gameName,
		Tag = shorten(item.isUniversal == true and "Universal" or (game and firstString(game.name)) or nil, 18),
		Creator = creator,
		Source = type(item.script) == "string" and item.script ~= "" and item.script or nil,
		Key = type(item.key) == "boolean" and item.key or nil,
		Verified = type(item.verified) == "boolean" and item.verified or nil,
		Patched = type(item.isPatched) == "boolean" and item.isPatched or nil,
		Universal = item.isUniversal == true,
		ScriptType = scriptType,
		Views = tonumber(item.views),
		Likes = tonumber(item.likeCount),
		Description = firstString(item.description, item.summary),
		Candidates = candidates,
	}
end

local function queryUrl(session)
	local http = game:GetService("HttpService")
	local params = {
		"q=" .. http:UrlEncode(session.Query),
		"page=" .. tostring(session.Page),
		"max=" .. tostring((Data.Search and Data.Search.PageSize) or 20),
		"strict=false",
		"sortBy=" .. session.Sort,
		"order=desc",
	}
	for name, spec in pairs(PARAMS) do
		local value = spec[2][session[name]]
		if value then
			params[#params + 1] = spec[1] .. "=" .. value
		end
	end
	return API .. "?" .. table.concat(params, "&")
end

local function runSearch(env)
	local session, jk = env.session, env.jk
	if session.Loading then
		return
	end
	if session.Query:gsub("%s+", "") == "" then
		Widgets.Notify(jk, "Search Scripts", "Enter a search term first.", "Warning")
		return
	end
	local http = jk and jk.Capabilities and jk.Capabilities:Get("HTTP")
	local json = jk and jk.Services and jk.Services:Get("HttpService")
	if not http or not http:IsAvailable() or not json then
		session.Error = "HTTP or JSON support is unavailable in this executor."
		env.rerender()
		return
	end
	session.SearchToken = (session.SearchToken or 0) + 1
	local token = session.SearchToken
	session.Loading, session.Error, session.Results = true, nil, {}
	session.Selected, session.Overview = nil, false
	env.rerender()
	task.delay(REQUEST_TIMEOUT, function()
		if session.Loading and session.SearchToken == token then
			session.SearchToken = token + 1
			session.Loading, session.Error = false, "ScriptBlox did not respond in time."
			env.rerender()
		end
	end)
	task.spawn(function()
		local ok, raw = http:Invoke("Get", queryUrl(session))
		if session.SearchToken ~= token then
			return
		end
		local decodedOk, payload = false, nil
		if ok and type(raw) == "string" then
			decodedOk, payload = pcall(function()
				return json:JSONDecode(raw)
			end)
		end
		if decodedOk and type(payload) == "table" and type(payload.result) == "table" and type(payload.result.scripts) == "table" then
			local results = {}
			for index, item in ipairs(payload.result.scripts) do
				if type(item) == "table" then
					results[#results + 1] = normalize(item, index)
				end
			end
			session.Results = results
			session.TotalPages = math.max(1, math.floor(tonumber(payload.result.totalPages) or 1))
			session.Error = nil
		else
			session.Results, session.TotalPages = {}, 1
			session.Error = (decodedOk and type(payload) == "table" and tostring(payload.message or "Unexpected ScriptBlox response.")) or tostring(raw or "Request failed or returned invalid JSON.")
		end
		session.Loading = false
		env.rerender()
	end)
end

local function saveResult(env, result)
	local session, store = env.session, env.store
	local target = store:FolderById(session.SaveTarget or store.SystemId) and session.SaveTarget or store.SystemId
	local entry = {
		Id = result.Id,
		Title = result.Title,
		Source = result.Source or "",
		Provider = "ScriptBlox",
		ProviderId = result.ProviderId,
		Slug = result.Slug,
		Creator = result.Creator or "Unknown creator",
		Game = result.Game or "Unknown game",
		Key = result.Key,
		Verified = result.Verified == true,
		Patched = result.Patched,
	}
	local ok, saved, folder = store:AddEntry(entry, target)
	if ok then
		Widgets.Notify(env.jk, "Script Center", "Saved '" .. saved.Title .. "' to " .. folder.Name .. ".", "Success")
	else
		Widgets.Notify(env.jk, "Script Center", tostring(saved), "Warning")
	end
	env.rerender()
end


local function badgesFor(result)
	local list = {}
	if result.Universal then
		list[#list + 1] = { "Universal", A.Main }
	end
	if result.Key == false then
		list[#list + 1] = { "No Key", C.Success }
	elseif result.Key == true then
		list[#list + 1] = { "Key required", C.Warning }
	end
	if result.Patched == false then
		list[#list + 1] = { "Unpatched", C.Muted }
	elseif result.Patched == true then
		list[#list + 1] = { "Patched", C.Danger }
	end
	if result.Verified == true then
		list[#list + 1] = { "ScriptBlox verified", C.Success }
	end
	if result.ScriptType == "free" then
		list[#list + 1] = { "Free", A.Light }
	elseif result.ScriptType == "paid" then
		list[#list + 1] = { "Paid", C.Warning }
	end
	return list
end

local function metricsText(result)
	local parts = {}
	local views, likes = Widgets.Short(result.Views), Widgets.Short(result.Likes)
	if views then
		parts[#parts + 1] = views .. " views"
	end
	if likes then
		parts[#parts + 1] = likes .. " likes"
	end
	return table.concat(parts, "  ·  ")
end

local function metaLine(result)
	local parts = {}
	if result.Game then
		parts[#parts + 1] = result.Game
	end
	if result.Creator then
		parts[#parts + 1] = "by " .. result.Creator
	end
	return table.concat(parts, "  ·  ")
end

----------------------------------------------------------------------------- shared pieces
local function openOverview(env, result)
	env.session.Selected = result.Id
	env.session.Overview = true
	env.rerender()
end

local function hitArea(parent, onClick)
	local hit = create("TextButton", { Name = "SelectResult", BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), ZIndex = 2, AutoButtonColor = false, Parent = parent })
	hit.Activated:Connect(onClick)
	return hit
end

-- Small bookmark button: saves the result into the folder chosen under Filters (or the overview's Save to).
local function saveButton(parent, env, result, position)
	local saved = env.store:IsSaved("ScriptBlox", result.ProviderId)
	local button = Theme.Button(parent, "", { Style = saved and "primary" or "ghost", Size = UDim2.fromOffset(24, 24), Position = position, Radius = 6, ZIndex = 4, Name = "SaveResult" }, function()
		if saved then
			Widgets.Notify(env.jk, "Script Center", "Already in your Library.", "Info")
		else
			saveResult(env, result)
		end
	end)
	Glyphs.Make("bookmark", button, 14, saved and C.White or A.Main, { Position = UDim2.new(0.5, -7, 0.5, -7), ZIndex = 5, Bg = saved and A.Strong or C.Panel2 })
	return button
end

----------------------------------------------------------------------------- Grid
local function gridCard(holder, env, result, index)
	local card = Theme.Card(holder, { Name = "Result_" .. result.Id, Order = index, Selected = env.session.Selected == result.Id, Clips = true })
	Widgets.Thumb(card, env, { Title = result.Title, Candidates = result.Candidates, Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 70), Radius = 7, InitialSize = 22 })
	hitArea(card, function()
		openOverview(env, result)
	end)
	local text = create("Frame", { Name = "Text", BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 80), Size = UDim2.new(1, -16, 0, 46), ClipsDescendants = true, Parent = card })
	create("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = text })
	Theme.Label(text, result.Title, { Size = UDim2.new(1, 0, 0, 16), Font = Theme.Font.Bold, TextSize = 11, Truncate = true, Order = 1 })
	Theme.Label(text, result.Game or result.Tag or "", { Size = UDim2.new(1, 0, 0, 14), Color = C.Muted, TextSize = 9, Truncate = true, Order = 2 })
	local line = result.Creator and ("by " .. result.Creator) or ""
	local metrics = metricsText(result)
	if metrics ~= "" then
		line = line ~= "" and (line .. "  ·  " .. metrics) or metrics
	end
	Theme.Label(text, line, { Size = UDim2.new(1, 0, 0, 14), Color = C.Faint, TextSize = 9, Truncate = true, Order = 3 })
	Theme.Button(card, "Overview", { Style = "ghost", Size = UDim2.new(1, -46, 0, 24), Position = UDim2.new(0, 8, 1, -32), Radius = 6, ZIndex = 4, Name = "OpenResult" }, function()
		openOverview(env, result)
	end)
	saveButton(card, env, result, UDim2.new(1, -32, 1, -32))
end

local function gridView(fill, env)
	local scroll = Theme.Scroll(fill, { Name = "SearchScroll" })
	local holder = create("Frame", { Name = "SearchGrid", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), Parent = scroll })
	local grid = create("UIGridLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.fromOffset(150, 166),
		Parent = holder,
	})
	local function fit()
		holder.Size = UDim2.new(1, 0, 0, grid.AbsoluteContentSize.Y)
	end
	grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	Theme.OnWidth(holder, function(width)
		local columns = math.clamp(math.floor((width + 8) / 158), 2, 5)
		grid.CellSize = UDim2.fromOffset(math.floor((width - 8 * (columns - 1)) / columns), 166)
		fit()
	end)
	for index, result in ipairs(env.session.Results) do
		gridCard(holder, env, result, index)
	end
end

----------------------------------------------------------------------------- List
local function listView(fill, env)
	local scroll = Theme.Scroll(fill, { Name = "SearchScroll" })
	local list = create("Frame", { Name = "SearchList", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = scroll })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	for index, result in ipairs(env.session.Results) do
		local row = Theme.Card(list, { Name = "Result_" .. result.Id, Size = UDim2.new(1, 0, 0, 52), Radius = 8, Order = index, Selected = env.session.Selected == result.Id })
		Widgets.Thumb(row, env, { Title = result.Title, Candidates = result.Candidates, Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(40, 40), Radius = 6, InitialSize = 14 })
		hitArea(row, function()
			openOverview(env, result)
		end)
		Theme.Label(row, result.Title, { Position = UDim2.fromOffset(54, 6), Size = UDim2.new(1, -54 - 72, 0, 16), Font = Theme.Font.Bold, TextSize = 11, Truncate = true })
		local meta = metaLine(result)
		if meta ~= "" then
			Theme.Label(row, meta, { Position = UDim2.fromOffset(54, 22), Size = UDim2.new(1, -54 - 72, 0, 14), Color = C.Muted, TextSize = 9, Truncate = true })
		end
		local bottom = metricsText(result)
		if bottom == "" and result.Tag then
			bottom = result.Tag
		end
		if bottom ~= "" then
			Theme.Label(row, bottom, { Position = UDim2.fromOffset(54, 35), Size = UDim2.new(1, -54 - 72, 0, 12), Color = C.Faint, TextSize = 9, Truncate = true })
		end
		saveButton(row, env, result, UDim2.new(1, -64, 0.5, -12))
		Icon.Create(row, { Kind = "chevron-right", Size = 14, Color = C.Muted, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), ZIndex = 3 })
	end
end

----------------------------------------------------------------------------- Overview
-- The selected script as a working page: details on the left, source on the right (tabs on narrow pages).
local function folderName(env)
	local session, store = env.session, env.store
	for _, folder in ipairs(store:Folders(true)) do
		if folder.Id == session.SaveTarget then
			return folder.Name
		end
	end
	return "Uncategorized"
end

local function cycleSaveTarget(env)
	local session = env.session
	local folders = env.store:Folders(true)
	local at = 1
	for position, folder in ipairs(folders) do
		if folder.Id == session.SaveTarget then
			at = position
		end
	end
	session.SaveTarget = folders[at % #folders + 1].Id
	env.rerender()
end

local function stepButton(right, kind, order, enabled, name, onClick)
	local button = Theme.Button(right, "", { Style = "ghost", Size = UDim2.fromOffset(24, 24), Radius = 6, Order = order, Enabled = enabled, Name = name }, onClick)
	Icon.Create(button, { Kind = kind, Size = 12, Color = C.Text, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 2 })
	return button
end

local function overview(page, env, result)
	local session = env.session
	local results = session.Results or {}
	local position = 1
	for index, candidate in ipairs(results) do
		if candidate.Id == result.Id then
			position = index
		end
	end
	local function step(delta)
		local target = results[position + delta]
		if target then
			session.Selected = target.Id
			env.rerender()
		end
	end
	local function close()
		session.Overview = false
		env.rerender()
	end
	Widgets.Header(page.Top, {
		Crumbs = {
			{ Text = "Script Center", OnClick = env.home },
			{ Text = "Search", OnClick = close },
			{ Text = result.Title },
		},
		OnBack = close,
		Extra = function(right, compact)
			local count = Theme.Label(right, string.format("%d / %d", position, #results), { Size = UDim2.fromOffset(40, 24), Color = C.Muted, TextSize = 9, Align = "Center", Order = 1 })
			count.Visible = not compact
			stepButton(right, "chevron-left", 2, position > 1, "PreviousResult", function()
				step(-1)
			end)
			stepButton(right, "chevron-right", 3, position < #results, "NextResult", function()
				step(1)
			end)
		end,
	})

	local saved = env.store:IsSaved("ScriptBlox", result.ProviderId)
	Widgets.Detail(page.Fill, env, {
		Key = "search:" .. result.Id,
		Title = result.Title,
		Meta = metaLine(result),
		ThumbCandidates = result.Candidates,
		Badges = badgesFor(result),
		Description = result.Description,
		DescriptionMissing = "ScriptBlox did not provide a description for this listing.",
		Metrics = metricsText(result),
		Primary = { Text = "Run", Enabled = result.Source ~= nil, OnClick = function()
			Widgets.Run(env.jk, result.Title, result.Source, "ScriptBlox: ", "Jkrouzt_ScriptBlox")
		end },
		Secondary = {
			{ Text = saved and "Saved" or "Save", Style = saved and "primary" or "ghost", OnClick = function()
				if saved then
					Widgets.Notify(env.jk, "Script Center", "Already in your Library.", "Info")
				else
					saveResult(env, result)
				end
			end },
			{ Text = "Copy source", Enabled = result.Source ~= nil, OnClick = function()
				Widgets.Copy(env.jk, result.Source, "Script Search")
			end },
			{ Text = "Save to: " .. folderName(env), Style = "quiet", OnClick = function()
				cycleSaveTarget(env)
			end },
		},
		Notes = { "Third-party listing from ScriptBlox. Run still goes through the Jkrouzt security gateway." },
		Tabs = { { Id = "Source", Label = "Source", Build = function(panel)
			if result.Source then
				Widgets.SourceView(panel, {
					Title = "THIRD-PARTY SOURCE · " .. result.Title,
					Source = result.Source,
					OnCopy = function()
						Widgets.Copy(env.jk, result.Source, "Script Search")
					end,
				})
			else
				Widgets.Empty(panel, "No source in this result", "ScriptBlox did not include source text for this listing, so it cannot be run or saved with code.", { Fill = true })
			end
		end } },
	})
end

----------------------------------------------------------------------------- search bar and filters
local function activeFilters(session)
	local count = 0
	for _, filter in ipairs(FILTERS) do
		if session[filter.Name] ~= "Any" then
			count = count + 1
		end
	end
	return count
end

local function searchBar(parent, env, order)
	local session = env.session
	local row = create("Frame", { Name = "SearchRow", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = order, Parent = parent })
	local filterCount = activeFilters(session)
	local filterWidth = filterCount > 0 and 84 or 66
	local searchWidth = 64
	local input = Theme.Input(row, { Name = "ScriptSearchQuery", Size = UDim2.new(1, -(filterWidth + searchWidth + 12), 1, 0), Text = session.Query, Placeholder = "Search scripts, games or creators…" })
	local function go()
		session.Query = input.Text
		session.Page = 1
		runSearch(env)
	end
	input.FocusLost:Connect(function(enter)
		session.Query = input.Text
		if enter then
			session.Page = 1
			runSearch(env)
		end
	end)
	Theme.Button(row, "Search", { Style = "primary", Size = UDim2.fromOffset(searchWidth, 28), Position = UDim2.new(1, -(filterWidth + searchWidth + 6), 0, 0), Name = "SearchGo" }, go)
	Theme.Button(row, filterCount > 0 and ("Filters · " .. filterCount) or "Filters", {
		Style = session.FiltersOpen and "primary" or "ghost", Size = UDim2.fromOffset(filterWidth, 28), Position = UDim2.new(1, -filterWidth, 0, 0), Name = "FiltersToggle",
	}, function()
		session.FiltersOpen = not session.FiltersOpen
		env.rerender()
	end)
end

local function chip(parent, text, order, onClick, active)
	local width = math.clamp(22 + #text * 6, 64, 220)
	return Theme.Button(parent, text, { Style = active and "primary" or "ghost", Size = UDim2.fromOffset(width, 24), Radius = 6, TextSize = 10, Order = order }, onClick)
end

local function filtersPanel(parent, env, order)
	local session = env.session
	local card = Theme.Card(parent, { Name = "FiltersPanel", Size = UDim2.new(1, 0, 0, 0), AutoY = true, Order = order })
	create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = card })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = card })
	local chips = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1, Parent = card })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = chips })

	local function refresh()
		session.Page = 1
		if session.Query:gsub("%s+", "") ~= "" then
			runSearch(env)
		else
			env.rerender()
		end
	end
	for index, filter in ipairs(FILTERS) do
		local current = session[filter.Name]
		local shown = current
		for text, key in pairs(filter.Map) do
			if key == current then
				shown = text
			end
		end
		chip(chips, filter.Name .. ": " .. shown, index, function()
			local at = 1
			for position, option in ipairs(filter.Options) do
				if filter.Map[option] == current then
					at = position
				end
			end
			session[filter.Name] = filter.Map[filter.Options[at % #filter.Options + 1]]
			refresh()
		end, current ~= "Any")
	end
	chip(chips, "Sort: " .. session.Sort, 6, function()
		local at = 1
		for position, option in ipairs(SORTS) do
			if option == session.Sort then
				at = position
			end
		end
		session.Sort = SORTS[at % #SORTS + 1]
		refresh()
	end, false)
	chip(chips, "Save to: " .. folderName(env), 7, function()
		cycleSaveTarget(env)
	end, true)

	if env.thumbs then
		Theme.Label(card, env.thumbs:StatusLine(), { AutoY = true, Color = C.Faint, TextSize = 9, Order = 2 })
		Theme.Button(card, "Clear thumbnail cache", { Style = "quiet", Size = UDim2.fromOffset(150, 24), Radius = 6, Order = 3 }, function()
			local removed, note = env.thumbs:ClearCache()
			Widgets.Notify(env.jk, "Script Search", note and (string.format("Removed %d cached thumbnail(s). %s", removed, note)) or string.format("Removed %d cached thumbnail(s).", removed), note and "Warning" or "Success")
			env.rerender()
		end)
	end
end

----------------------------------------------------------------------------- render
function Search.Render(stage, env)
	local session = env.session
	if session.SearchView ~= "Grid" and session.SearchView ~= "List" then
		session.SearchView = "Grid" -- the old Overview mode is now the selected script's own page
	end
	local results = session.Results or {}
	local page = Widgets.Page(stage)

	if session.Overview and session.Selected then
		for _, result in ipairs(results) do
			if result.Id == session.Selected then
				overview(page, env, result)
				return
			end
		end
	end
	session.Overview = false

	Widgets.Header(page.Top, {
		Crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Search" } },
		OnBack = env.back,
		Modes = MODES,
		Mode = session.SearchView,
		OnMode = function(mode)
			session.SearchView = mode
			env.rerender()
		end,
	})
	searchBar(page.Top, env, 2)
	if session.FiltersOpen then
		filtersPanel(page.Top, env, 3)
	end

	if session.Loading then
		Widgets.Empty(page.Fill, "Searching ScriptBlox", "Fetching public listings…", { Fill = true })
	elseif session.Error then
		local blank = session.Query:gsub("%s+", "") == ""
		Widgets.Empty(page.Fill, "Could not load results", shorten(tostring(session.Error), 180), {
			Fill = true,
			Tone = "Warning",
			Action = (not blank) and { Text = "Try again", OnClick = function()
				runSearch(env)
			end } or nil,
		})
	elseif #results == 0 then
		local fresh = session.Query == ""
		Widgets.Empty(page.Fill, fresh and "Ready to discover" or "No results to display", fresh and "Type a term above and press Search." or "Try a broader query or adjust the filters.", { Fill = true })
	else
		if session.SearchView == "List" then
			listView(page.Fill, env)
		else
			gridView(page.Fill, env)
		end
		Widgets.Pager(page.Bottom, {
			Page = session.Page,
			Total = session.TotalPages,
			Left = string.format("%s · page %d of %d", Widgets.Plural(#results, "result", "results"), session.Page, session.TotalPages),
			OnPage = function(target)
				session.Page = math.clamp(target, 1, session.TotalPages)
				runSearch(env)
			end,
			Order = 1,
		})
	end

	-- permanent safety notice and provider attribution
	local warning, accentHex = Theme.Hex(C.Warning), Theme.Hex(A.Main)
	Theme.Label(page.Bottom, '<font color="' .. warning .. '"><b>SAFETY NOTICE</b></font>  Third-party listings can be unsafe, outdated or malicious. Provider verification is not a Jkrouzt review and the built-in scan is a heuristic, not a sandbox: read the source first.  <font color="' .. accentHex .. '">Powered by ScriptBlox.com</font>', {
		AutoY = true, Color = C.Faint, TextSize = 9, Rich = true, Order = 2, Name = "SafetyNotice",
	})
end

-- Starts a search from outside the page (the landing's quick search): opens Search and runs the query.
function Search.Start(env, text)
	local session = env.session
	session.Query = tostring(text or "")
	session.Page = 1
	env.open("Search Scripts")
	runSearch(env)
end

Search.Run = runSearch
Search.Normalize = normalize
Search.QueryUrl = queryUrl

return Search
