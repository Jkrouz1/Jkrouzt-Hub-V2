-- UI/ScriptCenter/Widgets: pieces shared by every Script Center destination (page shell, header, detail view, pager, source viewer).
-- Script execution is NOT implemented here beyond forwarding to the existing gateway: Widgets.Run calls
-- jk.Security:Execute exactly as the previous Script Center did, and nothing else ever executes source.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Glyphs = ctx.Require("UI/ScriptCenter/Glyphs")
local Icon = ctx.Require("UI/Icon")
local create = Components.New

local Widgets = {}
local C = Theme.Color
local A = Theme.Accent

function Widgets.Notify(jk, title, body, level)
	if jk and jk.UI and jk.UI.Notify then
		jk.UI:Notify(title, body, level or "Info", 5)
	end
end

function Widgets.Copy(jk, source, title)
	local clip = jk and jk.Capabilities and jk.Capabilities:Get("Clipboard")
	if clip and type(source) == "string" and source ~= "" then
		local ok = clip:Invoke("Set", source)
		Widgets.Notify(jk, title or "Script Center", ok and "Source copied." or "Clipboard operation failed.", ok and "Success" or "Warning")
	else
		Widgets.Notify(jk, title or "Script Center", "No source or clipboard capability is available.", "Warning")
	end
end

-- The only execution path in the Script Center: the existing security gateway. A button press is the only trigger.
-- Run the gateway in its own task so a yielding third-party script cannot hold the button's UI callback open. This is NOT
-- a sandbox or a way to stop an infinite loop: Jkrouzt deliberately does not claim it can safely cancel user code.
local runSequence = 0
local activeRuns = {}
function Widgets.Run(jk, title, source, namePrefix, chunkName)
	if type(source) ~= "string" or source == "" then
		Widgets.Notify(jk, "Run Script", "No inline source is available. Nothing was executed.", "Warning")
		return
	end
	if not jk or not jk.Security then
		Widgets.Notify(jk, "Run Script", "Security gateway unavailable. Nothing was executed.", "Warning")
		return
	end
	runSequence += 1
	local runId = runSequence
	local displayName = tostring(title or "Untitled script")
	activeRuns[runId] = true
	Widgets.Notify(jk, "Run Script", "Security review started for '" .. displayName .. "'.", "Info")

	-- Inform the user about a long-running task, but never fabricate a timeout or attempt unsafe cancellation.
	task.delay(20, function()
		if activeRuns[runId] then
			Widgets.Notify(jk, "Run Script", "'" .. displayName .. "' has not returned after 20 seconds. It may still be running or yielding; Jkrouzt has not force-stopped it.", "Warning")
		end
	end)

	local okSpawn, spawnError = pcall(function()
		task.spawn(function()
			local ok, result = pcall(function()
				return jk.Security:Execute({ Kind = "source", Source = source, Name = tostring(namePrefix or "") .. displayName, ChunkName = chunkName })
			end)
			activeRuns[runId] = nil
			if not ok then
				Widgets.Notify(jk, "Run Script", "Security gateway raised an error: " .. tostring(result), "Warning")
				return
			end
			if type(result) ~= "table" then
				Widgets.Notify(jk, "Run Script", "The security gateway returned an invalid result. No success was reported.", "Warning")
				return
			end

			local review = type(result.Review) == "table" and result.Review or nil
			local message
			local level = "Warning"
			if result.Ran then
				if result.Ok then
					message, level = "Execution returned successfully.", "Success"
				else
					local detail = tostring(result.Error or "unknown runtime error")
					if detail:lower():find("timed out", 1, true) or detail:lower():find("timeout", 1, true) then
						message = "The source began running, but its runtime reported a timeout: " .. detail
					else
						message = "The source began running, then errored: " .. detail
					end
				end
			else
				local code = review and review.Code and (" [" .. tostring(review.Code) .. "]") or ""
				message = tostring((review and review.Message) or result.Error or result.Outcome or "The security gateway did not approve execution.") .. code
			end
			Widgets.Notify(jk, "Run Script", message, level)
		end)
	end)
	if not okSpawn then
		activeRuns[runId] = nil
		Widgets.Notify(jk, "Run Script", "Could not start the execution task: " .. tostring(spawnError), "Warning")
	end
end

function Widgets.Plural(count, one, many)
	return tostring(count) .. " " .. (count == 1 and one or many)
end

-- Compact number: 1200 -> 1.2K. Returns nil when the value is not a number (never invents one).
function Widgets.Short(value)
	local n = tonumber(value)
	if not n then
		return nil
	end
	if n >= 1000000 then
		return string.format("%.1fM", n / 1000000)
	elseif n >= 1000 then
		return string.format("%.1fK", n / 1000)
	end
	return tostring(math.floor(n))
end

----------------------------------------------------------------------------- page shell
-- Every destination is one fixed-size page: a top stack (header, toolbars), a bottom stack (pager, notices) and a fill region
-- between them. Lists scroll inside the fill region, so the hub's own scroll frame never has to move.
function Widgets.Page(stage)
	local top = create("Frame", { Name = "PageTop", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = stage })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = top })
	local bottom = create("Frame", { Name = "PageBottom", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = stage })
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = bottom })
	local fill = create("Frame", { Name = "PageFill", BackgroundTransparency = 1, Parent = stage })
	local function place()
		local t, b = math.floor(top.AbsoluteSize.Y), math.floor(bottom.AbsoluteSize.Y)
		local gapTop = t > 0 and 6 or 0
		local gapBottom = b > 0 and 6 or 0
		fill.Position = UDim2.fromOffset(0, t + gapTop)
		fill.Size = UDim2.new(1, 0, 1, -(t + gapTop + b + gapBottom))
	end
	top:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	bottom:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	place()
	return { Top = top, Fill = fill, Bottom = bottom }
end

-- Back button, breadcrumbs, optional segmented mode switch and extra buttons.
-- o: Crumbs = { {Text, OnClick?}, ... } (last is the current page), OnBack, Modes = { {Id, Label, Glyph}, ... }, Mode, OnMode,
--    Extra = function(row, compact), Order
function Widgets.Header(parent, o)
	local bar = create("Frame", { Name = "ScriptCenterHeader", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = o.Order or 1, Parent = parent })
	local back = Theme.Button(bar, "", { Style = "ghost", Size = UDim2.fromOffset(28, 28), Name = "BackButton" }, o.OnBack)
	Icon.Create(back, { Kind = "chevron-left", Size = 14, Color = C.Text, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 2 })

	local right = create("Frame", { Name = "HeaderRight", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, Parent = bar })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = right })
	local crumbs = create("Frame", { Name = "Breadcrumbs", BackgroundTransparency = 1, Position = UDim2.fromOffset(36, 0), Size = UDim2.new(1, -36, 1, 0), ClipsDescendants = true, Parent = bar })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = crumbs })
	local function fitCrumbs()
		crumbs.Size = UDim2.new(1, -(36 + math.floor(right.AbsoluteSize.X) + 8), 1, 0)
	end
	right:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitCrumbs)

	local lastCompact
	local function build(compact)
		for _, child in ipairs(crumbs:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end
		for _, child in ipairs(right:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end
		local list = o.Crumbs or {}
		local first = compact and #list or 1
		for index = first, #list do
			local crumb = list[index]
			local last = index == #list
			if index > first then
				Components.Label({ Parent = crumbs, Text = "›", TextSize = 11, TextColor3 = C.Faint, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), LayoutOrder = index * 2 - 1 })
			end
			local button = create("TextButton", {
				Name = "Crumb",
				BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				Font = last and Theme.Font.Bold or Theme.Font.Medium,
				TextSize = last and 11 or 10,
				TextColor3 = last and C.Text or C.Muted,
				Text = tostring(crumb.Text),
				AutoButtonColor = false,
				LayoutOrder = index * 2,
				Parent = crumbs,
			})
			if crumb.OnClick and not last then
				button.Activated:Connect(crumb.OnClick)
			end
		end
		if o.Extra then
			o.Extra(right, compact)
		end
		if o.Modes and #o.Modes > 0 then
			Theme.Seg(right, {
				Items = o.Modes,
				Value = o.Mode,
				OnChange = o.OnMode,
				ItemWidth = compact and 30 or 62,
				IconOnly = compact,
				Glyphs = Glyphs,
				Order = 10,
			})
		end
		fitCrumbs()
	end
	Theme.OnWidth(bar, function(width)
		local compact = width < 460
		if compact ~= lastCompact then
			lastCompact = compact
			build(compact)
		end
	end)
	if lastCompact == nil then
		lastCompact = false
		build(false)
	end
	return bar
end

----------------------------------------------------------------------------- misc
-- Centered notice card. o: Fill (stretch to the page), Action = { Text, OnClick }, Tone ("Warning" tints the border)
function Widgets.Empty(parent, heading, message, o)
	o = o or {}
	local fill = o.Fill == true
	local card = Theme.Card(parent, { Name = "EmptyState", Size = fill and UDim2.fromScale(1, 1) or UDim2.new(1, 0, 0, 0), AutoY = not fill, Order = o.Order or 3 })
	if o.Tone == "Warning" then
		local stroke = card:FindFirstChildWhichIsA("UIStroke")
		if stroke then
			stroke.Color = C.Warning
			stroke.Transparency = 0.5
		end
	end
	local inner = create("Frame", { Name = "Inner", BackgroundTransparency = 1, Size = UDim2.new(1, -28, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Parent = card })
	if fill then
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.5)
	else
		inner.Position = UDim2.fromOffset(14, 12)
		create("UIPadding", { PaddingBottom = UDim.new(0, 12), Parent = inner })
	end
	create("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = fill and Enum.HorizontalAlignment.Center or Enum.HorizontalAlignment.Left, Parent = inner })
	Theme.Label(inner, heading, { AutoY = true, Font = Theme.Font.Bold, TextSize = 12, Order = 1, Align = fill and "Center" or "Left" })
	Theme.Label(inner, message, { AutoY = true, Color = C.Muted, TextSize = 10, Order = 2, Align = fill and "Center" or "Left" })
	if o.Action then
		Theme.Button(inner, o.Action.Text, { Style = "primary", Size = UDim2.fromOffset(130, 26), Order = 3 }, o.Action.OnClick)
	end
	return card
end

-- Number window for the pager. Wide: 1 … p-1 p p+1 … total. Narrow: 1 … p … total.
local function pageWindow(page, total, wide)
	local list = {}
	local function add(value)
		list[#list + 1] = value
	end
	if total <= (wide and 6 or 3) then
		for p = 1, total do
			add(p)
		end
		return list
	end
	local from = wide and math.max(1, page - 1) or page
	local to = wide and math.min(total, page + 1) or page
	if from > 1 then
		add(1)
		if from > 2 then
			add("…")
		end
	end
	for p = from, to do
		add(p)
	end
	if to < total then
		if to < total - 1 then
			add("…")
		end
		add(total)
	end
	return list
end

-- o: Page, Total, OnPage(p), Left (caption shown at the left edge when there is room), Order
function Widgets.Pager(parent, o)
	local row = create("Frame", { Name = "Pager", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = o.Order or 20, Parent = parent })
	local caption = o.Left and Theme.Label(row, o.Left, { Size = UDim2.new(0.3, 0, 1, 0), Color = C.Faint, TextSize = 9, Truncate = true, Name = "Caption" }) or nil
	local pages = create("Frame", { Name = "PageButtons", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(1, 0, 1, 0), Parent = row })
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = pages })
	local built
	local function build(wide)
		if built == wide then
			return
		end
		built = wide
		for _, child in ipairs(pages:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end
		local order = 0
		local function nextOrder()
			order = order + 1
			return order
		end
		local function square(text, active, enabled, onClick)
			return Theme.Button(pages, text, { Style = active and "primary" or "ghost", Size = UDim2.fromOffset(24, 24), Radius = 6, Order = nextOrder(), Enabled = enabled }, onClick)
		end
		square("‹", false, o.Page > 1, function()
			o.OnPage(o.Page - 1)
		end)
		for _, value in ipairs(pageWindow(o.Page, o.Total, wide)) do
			if value == "…" then
				Components.Label({ Parent = pages, Text = "…", TextSize = 10, TextColor3 = C.Faint, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromOffset(14, 24), LayoutOrder = nextOrder() })
			else
				square(tostring(value), value == o.Page, true, function()
					if value ~= o.Page then
						o.OnPage(value)
					end
				end)
			end
		end
		square("›", false, o.Page < o.Total, function()
			o.OnPage(o.Page + 1)
		end)
	end
	Theme.OnWidth(row, function(width)
		build(width >= 360)
		if caption then
			caption.Visible = width >= 560
		end
	end)
	build(false)
	return row
end

----------------------------------------------------------------------------- thumbnails
-- The CustomAssets URI of a bundled thumbnail path, or nil when the executor cannot resolve it.
function Widgets.LocalAsset(env, path)
	if type(path) ~= "string" or path == "" then
		return nil
	end
	local ok, uri = pcall(function()
		local assets = env.jk and env.jk.Capabilities and env.jk.Capabilities:Get("CustomAssets")
		if not assets or not assets:IsAvailable() then
			return nil
		end
		local resolved, value = assets:Invoke("Resolve", path)
		if resolved and type(value) == "string" and value ~= "" then
			return value
		end
		return nil
	end)
	return ok and uri or nil
end

-- Flat thumbnail: a letter placeholder underneath, the image on top. A missing or failed image simply leaves the placeholder.
-- o: Title, Path (bundled file), Candidates (ScriptBlox image candidates), Size, Position, Radius, Order, ZIndex, InitialSize
function Widgets.Thumb(parent, env, o)
	local z = o.ZIndex or 1
	local holder = create("Frame", {
		Name = "Thumbnail",
		BackgroundColor3 = C.Panel2,
		BorderSizePixel = 0,
		Size = o.Size or UDim2.fromOffset(40, 40),
		Position = o.Position or UDim2.new(),
		LayoutOrder = o.Order or 0,
		ClipsDescendants = true,
		ZIndex = z,
		Parent = parent,
	})
	Components.Corner(o.Radius or 7).Parent = holder
	Components.Stroke(C.Line, 0.7, 1).Parent = holder
	Theme.Label(holder, Theme.Initial(o.Title), { Name = "Initial", Size = UDim2.fromScale(1, 1), Align = "Center", Font = Theme.Font.Bold, TextSize = o.InitialSize or 16, Color = C.Faint, ZIndex = z + 1 })
	local image = create("ImageLabel", { Name = "Image", BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, Image = "", ZIndex = z + 2, Parent = holder })
	local uri = Widgets.LocalAsset(env, o.Path)
	if uri then
		image.Image = uri
	elseif env.thumbs and type(o.Candidates) == "table" and #o.Candidates > 0 then
		env.thumbs:Bind(image, o.Candidates)
	end
	return holder, image
end

----------------------------------------------------------------------------- source viewer
-- Read-only source viewer that fills its parent. Third-party text: shown, never executed here.
-- o: Title, Source, Warning, OnCopy
local MAX_SHOWN = 20000
function Widgets.SourceView(parent, o)
	local card = Theme.Card(parent, { Name = "SourceViewer", Size = UDim2.fromScale(1, 1) })
	local head = create("Frame", { Name = "SourceHead", BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 6), Size = UDim2.new(1, -16, 0, 24), Parent = card })
	Theme.Label(head, o.Title or "SOURCE", { Size = UDim2.new(1, -70, 1, 0), Font = Theme.Font.Bold, TextSize = 9, Color = C.Warning, Truncate = true })
	if o.OnCopy then
		Theme.Button(head, "Copy", { Style = "ghost", Size = UDim2.fromOffset(60, 22), Position = UDim2.new(1, -60, 0, 1), Radius = 6, TextSize = 9 }, o.OnCopy)
	end
	local source = tostring(o.Source or "")
	local shown, truncated = source, false
	if #source > MAX_SHOWN then
		shown, truncated = source:sub(1, MAX_SHOWN), true
	end
	local note = o.Warning or "Third-party code. Read it before you run it; the security scan is a heuristic, not a sandbox."
	if truncated then
		note = note .. string.format(" Showing the first %d of %d characters; Copy copies everything.", MAX_SHOWN, #source)
	end
	local noteLabel = Theme.Label(card, note, { Position = UDim2.new(0, 10, 1, -34), Size = UDim2.new(1, -20, 0, 28), Color = C.Faint, TextSize = 9, Wrap = true })
	local scroll = Theme.Scroll(card, { Name = "SourceScroll", Position = UDim2.fromOffset(8, 34), Size = UDim2.new(1, -16, 1, -72), PadRight = 0 })
	scroll.BackgroundTransparency = 0
	scroll.BackgroundColor3 = C.Bg
	Components.Corner(7).Parent = scroll
	create("TextBox", {
		Name = "SourceText",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.new(1, -16, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		MultiLine = true,
		ClearTextOnFocus = false,
		TextEditable = false,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Enum.Font.Code,
		TextSize = 11,
		TextColor3 = C.Muted,
		Text = shown,
		PlaceholderText = "No source stored",
		Parent = scroll,
	})
	return card, noteLabel
end

----------------------------------------------------------------------------- detail view
-- One layout for a selected script, used by Gallery items, saved Library scripts and the Search overview: an info column
-- (thumbnail, title, badges, description, facts, actions) next to tabs (Source, Edit, ...). On narrow pages the info column
-- becomes the first tab. spec: Key, Thumb(holder), ThumbPath, ThumbCandidates, Title, Meta, Badges = { {text, color} },
--   Description, DescriptionMissing, Metrics, Facts = { {Label, Value} }, Links = { {Label, Value, OnClick} }, Notes = { text },
--   Primary = { Text, OnClick, Enabled }, Secondary = { { Text, OnClick, Enabled, Style } }, Tabs = { {Id, Label, Build(panel)} }
function Widgets.Detail(parent, env, spec)
	local session = env.session
	session.DetailTab = session.DetailTab or {}
	local tabs = spec.Tabs or {}
	local root = create("Frame", { Name = "ScriptDetail", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = parent })

	local info = Theme.Card(root, { Name = "DetailInfo", Size = UDim2.fromScale(1, 1) })
	local secondary = spec.Secondary or {}
	local rows = math.ceil(#secondary / 2)
	local actionsHeight = (spec.Primary and 28 or 0) + (rows > 0 and (rows * 26 + (rows - 1) * 6 + (spec.Primary and 6 or 0)) or 0)
	local scroll = Theme.Scroll(info, { Name = "InfoScroll", Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 1, -(16 + actionsHeight + (actionsHeight > 0 and 8 or 0))), PadRight = 6 })
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = scroll })
	local order = 0
	local function nextOrder()
		order = order + 1
		return order
	end
	if spec.ThumbPath or spec.ThumbCandidates or spec.Thumb then
		local holder = Widgets.Thumb(scroll, env, { Title = spec.Title, Path = spec.ThumbPath, Candidates = spec.ThumbCandidates, Size = UDim2.new(1, 0, 0, 100), Radius = 8, Order = nextOrder(), InitialSize = 26 })
		Theme.OnWidth(holder, function(width)
			holder.Size = UDim2.new(1, 0, 0, math.clamp(math.floor(width * 0.5), 70, 150))
		end)
	end
	Theme.Label(scroll, spec.Title, { AutoY = true, Font = Theme.Font.Bold, TextSize = 13, Order = nextOrder(), Name = "DetailTitle" })
	if spec.Meta and spec.Meta ~= "" then
		Theme.Label(scroll, spec.Meta, { AutoY = true, Color = C.Muted, TextSize = 10, Order = nextOrder() })
	end
	if spec.Badges and #spec.Badges > 0 then
		local row = Theme.PillRow(scroll, nextOrder())
		for position, badge in ipairs(spec.Badges) do
			Theme.Pill(row, badge[1], badge[2], { Order = position })
		end
	end
	if spec.Description then
		Theme.Label(scroll, spec.Description, { AutoY = true, TextSize = 10, Order = nextOrder(), Name = "DetailDescription" })
	elseif spec.DescriptionMissing then
		Theme.Label(scroll, spec.DescriptionMissing, { AutoY = true, Color = C.Faint, TextSize = 10, Order = nextOrder(), Name = "DetailDescription" })
	end
	if spec.Metrics and spec.Metrics ~= "" then
		Theme.Label(scroll, spec.Metrics, { AutoY = true, Color = C.Faint, TextSize = 9, Order = nextOrder() })
	end
	for _, fact in ipairs(spec.Facts or {}) do
		local block = create("Frame", { Name = "Fact", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = nextOrder(), Parent = scroll })
		create("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = block })
		Theme.Label(block, string.upper(tostring(fact[1])), { Size = UDim2.new(1, 0, 0, 12), Font = Theme.Font.Bold, TextSize = 8, Color = C.Faint, Order = 1 })
		Theme.Label(block, fact[2], { AutoY = true, Color = C.Muted, TextSize = 10, Order = 2 })
	end
	for _, link in ipairs(spec.Links or {}) do
		local row = Theme.Card(scroll, { Name = "DetailLink", Size = UDim2.new(1, 0, 0, 34), Radius = 7, Order = nextOrder(), Color = C.Panel2 })
		Theme.Label(row, string.upper(tostring(link[1])), { Position = UDim2.fromOffset(8, 3), Size = UDim2.new(1, -16, 0, 12), Font = Theme.Font.Bold, TextSize = 8, Color = C.Faint })
		Theme.Label(row, link[2], { Position = UDim2.fromOffset(8, 16), Size = UDim2.new(1, -16, 0, 14), Color = C.Muted, TextSize = 9, Truncate = true })
		local hit = create("TextButton", { BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), ZIndex = 3, AutoButtonColor = false, Parent = row })
		hit.Activated:Connect(link[3] or function() end)
	end
	for _, note in ipairs(spec.Notes or {}) do
		Theme.Label(scroll, note, { AutoY = true, Color = C.Faint, TextSize = 9, Order = nextOrder() })
	end

	if actionsHeight > 0 then
		local actions = create("Frame", { Name = "DetailActions", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 8, 1, -8), Size = UDim2.new(1, -16, 0, actionsHeight), Parent = info })
		create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = actions })
		if spec.Primary then
			Theme.Button(actions, spec.Primary.Text, { Style = "primary", Size = UDim2.new(1, 0, 0, 28), Order = 1, Enabled = spec.Primary.Enabled, Name = "PrimaryAction" }, spec.Primary.OnClick)
		end
		if #secondary > 0 then
			local grid = create("Frame", { Name = "SecondaryActions", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, rows * 26 + (rows - 1) * 6), LayoutOrder = 2, Parent = actions })
			create("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 26), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = grid })
			for index, action in ipairs(secondary) do
				Theme.Button(grid, action.Text, { Style = action.Style or "ghost", Size = UDim2.new(0.5, -3, 0, 26), Order = index, Enabled = action.Enabled }, action.OnClick)
			end
		end
	end

	-- right side: tab bar and panels
	local right = create("Frame", { Name = "DetailRight", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = root })
	local tabBar = create("Frame", { Name = "DetailTabs", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), Parent = right })
	local region = create("Frame", { Name = "DetailPanels", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -32), Parent = right })
	local panels = {}
	local current = session.DetailTab[spec.Key]
	local wideMode
	local layoutNow

	local function ensurePanel(id)
		if panels[id] then
			return panels[id]
		end
		for _, tab in ipairs(tabs) do
			if tab.Id == id then
				local panel = create("Frame", { Name = "Panel_" .. tostring(id), BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = region })
				panels[id] = panel
				tab.Build(panel)
				return panel
			end
		end
		return nil
	end

	local function paint()
		for _, child in ipairs(tabBar:GetChildren()) do
			child:Destroy()
		end
		local items = {}
		if not wideMode then
			items[#items + 1] = { Id = "Info", Label = "Overview" }
		end
		for _, tab in ipairs(tabs) do
			items[#items + 1] = { Id = tab.Id, Label = tab.Label }
		end
		if #items > 1 then
			Theme.Seg(tabBar, { Items = items, Value = current, ItemWidth = wideMode and 70 or 78, OnChange = function(id)
				current = id
				session.DetailTab[spec.Key] = id
				layoutNow()
			end })
		else
			Theme.Section(tabBar, items[1] and items[1].Label or "Details")
		end
		info.Visible = wideMode or current == "Info"
		for id, panel in pairs(panels) do
			panel.Visible = (current == id) and (wideMode or current ~= "Info")
		end
		if current ~= "Info" then
			local panel = ensurePanel(current)
			if panel then
				panel.Visible = true
			end
		end
	end

	layoutNow = function()
		local width = math.floor(root.AbsoluteSize.X)
		if width <= 0 then
			return
		end
		local wide = width >= 540
		if wide then
			local infoWidth = math.clamp(math.floor(width * 0.36), 190, 280)
			info.Position = UDim2.new()
			info.Size = UDim2.new(0, infoWidth, 1, 0)
			right.Position = UDim2.fromOffset(infoWidth + 8, 0)
			right.Size = UDim2.new(1, -(infoWidth + 8), 1, 0)
			if current == nil or current == "Info" then
				current = tabs[1] and tabs[1].Id or "Info"
			end
		else
			info.Position = UDim2.fromOffset(0, 32)
			info.Size = UDim2.new(1, 0, 1, -32)
			right.Position = UDim2.new()
			right.Size = UDim2.fromScale(1, 1)
			if current == nil then
				current = "Info"
			end
		end
		wideMode = wide
		paint()
	end

	Theme.OnSize(root, function()
		layoutNow()
	end)
	return root
end

return Widgets
