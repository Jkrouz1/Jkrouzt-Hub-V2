-- UI/ScriptCenter/Library: Script Library, a file-manager for saved scripts.
-- Cards, rows and switcher pages all represent FOLDERS. Grid, Switcher and List read the same store:Folders() list, so a
-- mode change never loses the selected folder or touches saved data. Opening a folder shows its real scripts; opening a script
-- shows its details, stored source and editor on the same fixed page.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Glyphs = ctx.Require("UI/ScriptCenter/Glyphs")
local Widgets = ctx.Require("UI/ScriptCenter/Widgets")
local Icon = ctx.Require("UI/Icon")
local create = Components.New
local C = Theme.Color
local A = Theme.Accent

local Library = {}

local MODES = {
	{ Id = "Switcher", Label = "Switcher", Glyph = "layers" },
	{ Id = "Grid", Label = "Grid", Glyph = "grid" },
	{ Id = "List", Label = "List", Glyph = "list" },
}

local function scriptsText(count)
	return count == 1 and "1 script" or (tostring(count) .. " scripts")
end

local function chevron(parent)
	return Icon.Create(parent, { Kind = "chevron-right", Size = 14, Color = C.Muted, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), ZIndex = 2 })
end

local function hitArea(parent, onClick)
	local hit = create("TextButton", { Name = "Open", BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), ZIndex = 3, AutoButtonColor = false, Parent = parent })
	hit.Activated:Connect(onClick)
	return hit
end

local function glyphChip(parent, kind, size, position)
	local chip = create("Frame", { Name = "Chip", BackgroundColor3 = A.Wash, BorderSizePixel = 0, Position = position, Size = UDim2.fromOffset(size, size), Parent = parent })
	Components.Corner(7).Parent = chip
	Components.Stroke(A.Main, 0.7, 1).Parent = chip
	Glyphs.Make(kind, chip, math.floor(size * 0.55), A.Main, { Position = UDim2.new(0.5, -math.floor(size * 0.275), 0.5, -math.floor(size * 0.275)), ZIndex = 2 })
	return chip
end

----------------------------------------------------------------------------- folder actions
local function openFolder(env, folder)
	env.session.FolderSel = folder.Id
	env.push("LibraryFolder:" .. folder.Id)
end

local function confirmDeleteFolder(env, folder)
	local key = "folder:" .. folder.Id
	if env.session.DeleteConfirm ~= key then
		env.session.DeleteConfirm = key
		Widgets.Notify(env.jk, "Script Library", "Press Delete again to remove the folder. Its scripts move to Uncategorized.", "Warning")
		env.rerender()
		return false
	end
	env.session.DeleteConfirm = nil
	local ok, moved = env.store:DeleteFolder(folder.Id)
	if ok then
		Widgets.Notify(env.jk, "Script Library", moved > 0 and string.format("Folder deleted. %s moved to Uncategorized.", Widgets.Plural(moved, "script", "scripts")) or "Folder deleted.", "Success")
	else
		Widgets.Notify(env.jk, "Script Library", tostring(moved), "Warning")
	end
	return ok
end

-- One-line editor card: input, confirm, cancel, with the error underneath. o: Title, Text, Placeholder, Confirm, OnConfirm(text), OnCancel, Error, OnText
local function inlineEditor(parent, name, o)
	local card = Theme.Card(parent, { Name = name, Size = UDim2.new(1, 0, 0, 0), AutoY = true, Order = o.Order })
	create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), Parent = card })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = card })
	local row = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 1, Parent = card })
	local input = Theme.Input(row, { Name = name .. "Input", Size = UDim2.new(1, -150, 1, 0), Text = o.Text, Placeholder = o.Placeholder })
	local function confirm()
		o.OnConfirm(input.Text)
	end
	input.FocusLost:Connect(function(enter)
		if o.OnText then
			o.OnText(input.Text)
		end
		if enter then
			confirm()
		end
	end)
	Theme.Button(row, o.Confirm, { Style = "primary", Size = UDim2.fromOffset(76, 28), Position = UDim2.new(1, -144, 0, 0) }, confirm)
	Theme.Button(row, "Cancel", { Style = "quiet", Size = UDim2.fromOffset(64, 28), Position = UDim2.new(1, -64, 0, 0) }, o.OnCancel)
	if o.Error then
		Theme.Label(card, o.Error, { AutoY = true, Color = C.Warning, TextSize = 9, Order = 2 })
	end
	return card
end

----------------------------------------------------------------------------- script rows
local function scriptRow(parent, env, entry, order, rich)
	local height = rich and 44 or 36
	local row = Theme.Card(parent, { Name = "SavedScript_" .. entry.Id, Size = UDim2.new(1, 0, 0, height), Radius = 8, Order = order })
	local thumbSize = height - 12
	Widgets.Thumb(row, env, { Title = entry.Title, Path = entry.ThumbnailPath, Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(thumbSize, thumbSize), Radius = 6, InitialSize = 12 })
	local left = thumbSize + 14
	if rich then
		Theme.Label(row, entry.Title, { Position = UDim2.fromOffset(left, 6), Size = UDim2.new(1, -left - 30, 0, 16), Font = Theme.Font.Bold, TextSize = 11, Truncate = true })
		Theme.Label(row, tostring(entry.OriginLabel or entry.Provider) .. "  ·  " .. tostring(entry.Creator) .. "  ·  " .. tostring(entry.Game), { Position = UDim2.fromOffset(left, 23), Size = UDim2.new(1, -left - 30, 0, 14), Color = C.Muted, TextSize = 9, Truncate = true })
	else
		Theme.Label(row, entry.Title, { Position = UDim2.fromOffset(left, 0), Size = UDim2.new(1, -left - 30, 1, 0), Font = Theme.Font.Medium, TextSize = 10, Truncate = true })
	end
	chevron(row)
	hitArea(row, function()
		env.push("LibraryEntry:" .. entry.Id)
	end)
	return row
end

----------------------------------------------------------------------------- Grid
local function gridView(fill, env, folders)
	local session = env.session
	local scroll = Theme.Scroll(fill, { Name = "LibraryScroll" })
	local holder = create("Frame", { Name = "LibraryFolderGrid", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), Parent = scroll })
	local grid = create("UIGridLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
		VerticalAlignment = Enum.VerticalAlignment.Top,
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.fromOffset(150, 60),
		Parent = holder,
	})
	local function fit()
		holder.Size = UDim2.new(1, 0, 0, grid.AbsoluteContentSize.Y)
	end
	grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
	Theme.OnWidth(holder, function(width)
		local columns = math.clamp(math.floor((width + 8) / 168), 1, 4)
		grid.CellSize = UDim2.fromOffset(math.floor((width - 8 * (columns - 1)) / columns), 58)
		fit()
	end)
	for index, folder in ipairs(folders) do
		local card = Theme.Card(holder, { Name = "Folder_" .. folder.Id, Order = index, Selected = session.FolderSel == folder.Id })
		glyphChip(card, "folder", 34, UDim2.fromOffset(10, 12))
		Theme.Label(card, folder.Name, { Position = UDim2.fromOffset(54, 10), Size = UDim2.new(1, -90, 0, 18), Font = Theme.Font.Bold, TextSize = 11, Truncate = true })
		Theme.Label(card, scriptsText(folder.Count), { Position = UDim2.fromOffset(54, 29), Size = UDim2.new(1, -90, 0, 16), Color = C.Muted, TextSize = 9 })
		chevron(card)
		hitArea(card, function()
			openFolder(env, folder)
		end)
	end
end

----------------------------------------------------------------------------- List
local function listView(fill, env, folders)
	local session = env.session
	local scroll = Theme.Scroll(fill, { Name = "LibraryScroll" })
	local list = create("Frame", { Name = "LibraryFolderList", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = scroll })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	for index, folder in ipairs(folders) do
		local row = Theme.Card(list, { Name = "FolderRow_" .. folder.Id, Size = UDim2.new(1, 0, 0, 44), Order = index, Selected = session.FolderSel == folder.Id })
		glyphChip(row, "folder", 28, UDim2.fromOffset(8, 8))
		Theme.Label(row, folder.Name, { Position = UDim2.fromOffset(46, 0), Size = UDim2.new(1, -140, 1, 0), Font = Theme.Font.Bold, TextSize = 11, Truncate = true })
		Theme.Label(row, scriptsText(folder.Count), { Position = UDim2.new(1, -96, 0, 0), Size = UDim2.fromOffset(70, 44), Color = C.Muted, TextSize = 9, Align = "Right" })
		chevron(row)
		hitArea(row, function()
			openFolder(env, folder)
		end)
	end
end

----------------------------------------------------------------------------- Switcher
local function switcherView(fill, env, folders)
	local session = env.session
	local count = #folders
	local index = math.clamp(session.LibrarySlide or 1, 1, count)
	if session.FolderSel then
		for position, candidate in ipairs(folders) do
			if candidate.Id == session.FolderSel then
				index = position
			end
		end
	end
	session.LibrarySlide = index
	local folder = folders[index]
	session.FolderSel = folder.Id

	local function go(target)
		session.LibrarySlide = target
		session.FolderSel = folders[target].Id
		env.rerender()
	end

	local card = Theme.Card(fill, { Name = "SwitcherCard", Size = UDim2.fromScale(1, 1) })
	-- header: previous, name and position, next
	Theme.Button(card, "", { Style = "ghost", Size = UDim2.fromOffset(28, 28), Position = UDim2.fromOffset(8, 8), Name = "SwitcherPrev", Enabled = count > 1 }, function()
		go((index - 2) % count + 1)
	end)
	Icon.Create(card, { Kind = "chevron-left", Size = 14, Color = C.Text, Position = UDim2.fromOffset(15, 15), ZIndex = 4 })
	Theme.Button(card, "", { Style = "ghost", Size = UDim2.fromOffset(28, 28), Position = UDim2.new(1, -36, 0, 8), Name = "SwitcherNext", Enabled = count > 1 }, function()
		go(index % count + 1)
	end)
	Icon.Create(card, { Kind = "chevron-right", Size = 14, Color = C.Text, Position = UDim2.new(1, -29, 0, 15), ZIndex = 4 })
	Theme.Label(card, folder.Name, { Position = UDim2.fromOffset(44, 6), Size = UDim2.new(1, -88, 0, 20), Font = Theme.Font.Bold, TextSize = 13, Truncate = true, Align = "Center" })
	local dots = create("Frame", { Name = "PositionDots", BackgroundTransparency = 1, Position = UDim2.fromOffset(44, 27), Size = UDim2.new(1, -88, 0, 10), Parent = card })
	if count <= 12 then
		create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = dots })
		for position = 1, count do
			local active = position == index
			local dot = create("TextButton", {
				Name = "Position_" .. position,
				BackgroundColor3 = active and A.Main or C.Line,
				BorderSizePixel = 0,
				Text = "",
				Size = UDim2.fromOffset(active and 8 or 6, active and 8 or 6),
				AutoButtonColor = false,
				LayoutOrder = position,
				Parent = dots,
			})
			Components.Corner(99).Parent = dot
			dot.Activated:Connect(function()
				go(position)
			end)
		end
	else
		Theme.Label(dots, string.format("%d / %d", index, count), { Size = UDim2.fromScale(1, 1), Align = "Center", Color = C.Muted, TextSize = 9 })
	end

	local subtitle = scriptsText(folder.Count) .. ((folder.Description or "") ~= "" and ("  ·  " .. folder.Description) or "")
	Theme.Label(card, subtitle, { Position = UDim2.fromOffset(12, 44), Size = UDim2.new(1, -24, 0, 14), Color = C.Muted, TextSize = 9, Truncate = true })
	local line = Theme.Divider(card)
	line.Position = UDim2.fromOffset(12, 64)
	line.Size = UDim2.new(1, -24, 0, 1)

	local entries = env.store:EntriesIn(folder.Id)
	local listArea = Theme.Scroll(card, { Name = "SwitcherScripts", Position = UDim2.fromOffset(10, 72), Size = UDim2.new(1, -20, 1, -118) })
	if #entries == 0 then
		Theme.Label(listArea, "This folder is empty.", { Size = UDim2.new(1, 0, 0, 24), Color = C.Faint, TextSize = 10 })
	else
		create("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = listArea })
		for position, entry in ipairs(entries) do
			scriptRow(listArea, env, entry, position, false)
		end
	end
	Theme.Button(card, "Open folder", { Style = "primary", Size = UDim2.new(1, -20, 0, 28), Position = UDim2.new(0, 10, 1, -38), Name = "OpenSelectedFolder" }, function()
		openFolder(env, folder)
	end)
end

----------------------------------------------------------------------------- Library root
function Library.Render(stage, env)
	local session = env.session
	if session.LibraryView == "Scroll" or (session.LibraryView ~= "Grid" and session.LibraryView ~= "List" and session.LibraryView ~= "Switcher") then
		session.LibraryView = session.LibraryView == "Scroll" and "List" or "Grid"
	end
	local folders = env.store:Folders(false)
	local page = Widgets.Page(stage)

	Widgets.Header(page.Top, {
		Crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Library" } },
		OnBack = env.back,
		Modes = MODES,
		Mode = session.LibraryView,
		OnMode = function(mode)
			session.LibraryView = mode
			env.rerender()
		end,
		Extra = function(right, compact)
			Theme.Button(right, compact and "+" or "+  Folder", { Style = session.NewFolder and "primary" or "ghost", Size = UDim2.fromOffset(compact and 28 or 78, 24), Order = 1, Name = "NewFolderButton" }, function()
				session.NewFolder = not session.NewFolder
				session.FolderError = nil
				env.rerender()
			end)
		end,
	})

	local label, detail = env.store:StatusText()
	local statusColor = label == "Saved to disk" and C.Success or (label == "Saving…" and A.Main or C.Warning)
	local status = Theme.PillRow(page.Top, 2)
	Theme.Pill(status, label, statusColor, { Order = 1 })
	Theme.Pill(status, string.format("%s in %s", Widgets.Plural(env.store:TotalScripts(), "script", "scripts"), Widgets.Plural(#folders, "folder", "folders")), A.Main, { Order = 2 })
	if detail ~= "" then
		Theme.Label(page.Top, detail, { AutoY = true, Color = C.Faint, TextSize = 9, Order = 3 })
	end

	if session.NewFolder then
		inlineEditor(page.Top, "NewFolderEditor", {
			Order = 4,
			Text = session.NewFolderText,
			Placeholder = "Folder name (up to 28 characters)",
			Confirm = "Create",
			Error = session.FolderError,
			OnText = function(text)
				session.NewFolderText = text
			end,
			OnConfirm = function(text)
				local ok, result = env.store:CreateFolder(text)
				if ok then
					session.NewFolder, session.NewFolderText, session.FolderError = false, "", nil
					session.FolderSel = result.Id
					Widgets.Notify(env.jk, "Script Library", "Folder '" .. result.Name .. "' created.", "Success")
				else
					session.NewFolderText, session.FolderError = text, tostring(result)
				end
				env.rerender()
			end,
			OnCancel = function()
				session.NewFolder, session.NewFolderText, session.FolderError = false, "", nil
				env.rerender()
			end,
		})
	end

	if #folders == 0 then
		Widgets.Empty(page.Fill, "No folders yet", "Create a folder to start organizing scripts. Scripts you save from Script Search appear in the folder you choose.", {
			Fill = true,
			Action = { Text = "+  New Folder", OnClick = function()
				session.NewFolder = true
				env.rerender()
			end },
		})
		return
	end
	if session.LibraryView == "Switcher" then
		switcherView(page.Fill, env, folders)
	elseif session.LibraryView == "List" then
		listView(page.Fill, env, folders)
	else
		gridView(page.Fill, env, folders)
	end
end

----------------------------------------------------------------------------- folder contents
function Library.RenderFolder(stage, env, folderId)
	local session = env.session
	local store = env.store
	local folder = store:FolderById(folderId)
	local page = Widgets.Page(stage)
	if not folder then
		Widgets.Header(page.Top, { Crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Library", OnClick = function() env.jump("Library") end }, { Text = "Folder" } }, OnBack = env.back })
		Widgets.Empty(page.Fill, "Folder not found", "This folder may have been deleted or renamed.", { Fill = true })
		return
	end
	local entries = store:EntriesIn(folder.Id)
	Widgets.Header(page.Top, {
		Crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Library", OnClick = function() env.jump("Library") end }, { Text = folder.Name } },
		OnBack = env.back,
		Extra = function(right)
			Theme.Pill(right, scriptsText(folder.Count), A.Main, { Order = 1 })
		end,
	})

	if not folder.System then
		local bar = create("Frame", { Name = "FolderToolbar", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 2, Parent = page.Top })
		create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = bar })
		Theme.Button(bar, "Rename", { Style = session.Renaming == folder.Id and "primary" or "ghost", Size = UDim2.fromOffset(78, 26), Order = 1 }, function()
			session.Renaming = (session.Renaming == folder.Id) and nil or folder.Id
			session.FolderError = nil
			env.rerender()
		end)
		local armed = session.DeleteConfirm == "folder:" .. folder.Id
		Theme.Button(bar, armed and "Confirm delete" or "Delete folder", { Style = armed and "danger" or "quiet", Size = UDim2.fromOffset(armed and 106 or 92, 26), Order = 2 }, function()
			if confirmDeleteFolder(env, folder) then
				env.back()
			end
		end)
		if armed then
			Theme.Label(page.Top, "Scripts in this folder are not deleted; they move to Uncategorized.", { AutoY = true, Color = C.Warning, TextSize = 9, Order = 3 })
		end
		if session.Renaming == folder.Id then
			inlineEditor(page.Top, "RenameEditor", {
				Order = 4,
				Text = folder.Name,
				Placeholder = "Folder name",
				Confirm = "Save name",
				Error = session.FolderError,
				OnConfirm = function(text)
					local ok, result = store:RenameFolder(folder.Id, text)
					if ok then
						session.Renaming, session.FolderError = nil, nil
						Widgets.Notify(env.jk, "Script Library", "Folder renamed.", "Success")
					else
						session.FolderError = tostring(result)
					end
					env.rerender()
				end,
				OnCancel = function()
					session.Renaming, session.FolderError = nil, nil
					env.rerender()
				end,
			})
		end
	end

	if #entries == 0 then
		Widgets.Empty(page.Fill, "This folder is empty", "Save a script from Script Search and choose this folder under Filters, Save to.", {
			Fill = true,
			Action = { Text = "Open Script Search", OnClick = function()
				env.jump("Search Scripts")
			end },
		})
		return
	end
	local scroll = Theme.Scroll(page.Fill, { Name = "FolderContentsScroll" })
	local list = create("Frame", { Name = "FolderContents", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = scroll })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	for index, entry in ipairs(entries) do
		scriptRow(list, env, entry, index, true)
	end
end

----------------------------------------------------------------------------- saved script details
local function editPanel(panel, env, entry, folder)
	local session = env.session
	local store = env.store
	if session.EditEntry ~= entry.Id then
		session.EditEntry, session.EditTitle, session.EditFolder = entry.Id, nil, nil
	end
	local card = Theme.Card(panel, { Name = "EditMetadata", Size = UDim2.fromScale(1, 1) })
	local scroll = Theme.Scroll(card, { Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 1, -16) })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = scroll })
	Theme.Section(scroll, "Edit details", { Order = 1 })
	local titleBox = Theme.Input(scroll, { Name = "EditTitle", Text = session.EditTitle or entry.Title, Placeholder = "Script title", Order = 2 })
	Theme.Label(scroll, "Folder", { Size = UDim2.new(1, 0, 0, 14), Color = C.Muted, TextSize = 9, Order = 3 })
	local chosen = session.EditFolder or folder.Id
	local chips = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4, Parent = scroll })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Wraps = true, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = chips })
	for index, option in ipairs(store:Folders(true)) do
		local width = math.clamp(24 + #option.Name * 6, 56, 200)
		Theme.Button(chips, option.Name, { Style = option.Id == chosen and "primary" or "ghost", Size = UDim2.fromOffset(width, 24), Radius = 6, Order = index }, function()
			session.EditTitle, session.EditFolder = titleBox.Text, option.Id
			env.rerender()
		end)
	end
	Theme.Button(scroll, "Save changes", { Style = "primary", Size = UDim2.new(1, 0, 0, 28), Order = 5 }, function()
		local ok, result = store:UpdateEntry(entry.Id, titleBox.Text, chosen)
		if ok then
			session.EditEntry, session.EditTitle, session.EditFolder = nil, nil, nil
			Widgets.Notify(env.jk, "Script Library", "Saved script updated.", "Success")
		else
			Widgets.Notify(env.jk, "Script Library", tostring(result), "Warning")
		end
		env.rerender()
	end)
	Theme.Divider(scroll, 6)
	local armed = session.DeleteConfirm == "entry:" .. entry.Id
	Theme.Button(scroll, armed and "CONFIRM DELETE" or "REMOVE ENTRY", { Style = armed and "danger" or "quiet", Size = UDim2.new(1, 0, 0, 28), Order = 7 }, function()
		if session.DeleteConfirm ~= "entry:" .. entry.Id then
			session.DeleteConfirm = "entry:" .. entry.Id
			Widgets.Notify(env.jk, "Script Library", "Press Remove again to permanently remove this saved script.", "Warning")
			env.rerender()
			return
		end
		session.DeleteConfirm = nil
		if store:RemoveEntry(entry.Id) then
			Widgets.Notify(env.jk, "Script Library", "Saved script removed.", "Success")
			env.back()
		end
	end)
	if armed then
		Theme.Label(scroll, "This cannot be undone.", { AutoY = true, Color = C.Warning, TextSize = 9, Order = 8 })
	end
end

function Library.RenderEntry(stage, env, entryId)
	local store = env.store
	local entry = store:GetEntry(entryId)
	local page = Widgets.Page(stage)
	if not entry then
		Widgets.Header(page.Top, { Crumbs = { { Text = "Script Center", OnClick = env.home }, { Text = "Library", OnClick = function() env.jump("Library") end }, { Text = "Script" } }, OnBack = env.back })
		Widgets.Empty(page.Fill, "Entry not found", "This saved entry may have been removed or changed.", { Fill = true })
		return
	end
	local folder = store:FolderOfEntry(entry)
	Widgets.Header(page.Top, {
		Crumbs = {
			{ Text = "Script Center", OnClick = env.home },
			{ Text = "Library", OnClick = function() env.jump("Library") end },
			{ Text = folder.Name, OnClick = function() env.jump("LibraryFolder:" .. folder.Id, { "Library" }) end },
			{ Text = entry.Title },
		},
		OnBack = env.back,
	})

	local badges = { { "Folder: " .. folder.Name, A.Main } }
	if entry.OriginLabel then
		badges[#badges + 1] = { tostring(entry.OriginLabel), A.Main }
	end
	if entry.Trust then
		badges[#badges + 1] = { "Unverified source", C.Warning }
	end
	if entry.Provider == "ScriptBlox" then
		badges[#badges + 1] = { "Third-party", C.Warning }
		if entry.Key == true then
			badges[#badges + 1] = { "Key required", C.Warning }
		elseif entry.Key == false then
			badges[#badges + 1] = { "No key", C.Success }
		end
	end
	local facts = {}
	if entry.OriginalConcept then
		facts[#facts + 1] = { "Original concept", tostring(entry.OriginalConcept) }
	end
	if entry.ModifiedBy then
		facts[#facts + 1] = { "Modified by", tostring(entry.ModifiedBy) }
	end
	local links = {}
	if type(entry.CreatorProfile) == "string" and entry.CreatorProfile ~= "" then
		links[#links + 1] = { "Creator profile · tap to copy", entry.CreatorProfile, function()
			Widgets.Copy(env.jk, entry.CreatorProfile, "Creator profile")
		end }
	end
	if type(entry.SourceReference) == "string" and entry.SourceReference ~= "" then
		links[#links + 1] = { "Original script reference · tap to copy", entry.SourceReference, function()
			Widgets.Copy(env.jk, entry.SourceReference, "Original script reference")
		end }
	end

	Widgets.Detail(page.Fill, env, {
		Key = "entry:" .. entry.Id,
		Title = entry.Title,
		Meta = tostring(entry.Provider) .. "  ·  " .. tostring(entry.Creator) .. "  ·  " .. tostring(entry.Game),
		ThumbPath = entry.ThumbnailPath,
		Badges = badges,
		Facts = facts,
		Links = links,
		Primary = { Text = "Run", OnClick = function()
			Widgets.Run(env.jk, entry.Title, entry.Source, "Library: ", "Jkrouzt_Library")
		end },
		Secondary = { { Text = "Copy source", OnClick = function()
			Widgets.Copy(env.jk, entry.Source, "Script Library")
		end } },
		Tabs = {
			{ Id = "Source", Label = "Source", Build = function(panel)
				Widgets.SourceView(panel, {
					Title = "STORED SOURCE · UNTRUSTED",
					Source = entry.Source,
					OnCopy = function()
						Widgets.Copy(env.jk, entry.Source, "Script Library")
					end,
				})
			end },
			{ Id = "Edit", Label = "Edit", Build = function(panel)
				editPanel(panel, env, entry, folder)
			end },
		},
	})
end

return Library
