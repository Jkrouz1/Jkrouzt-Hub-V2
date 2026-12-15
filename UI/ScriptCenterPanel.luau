-- UI/ScriptCenterPanel: Script Center controller shared by Modern, Classic and Mobile.
-- It owns the session (route, navigation stack, search state), creates the Library store and the thumbnail resolver once
-- per runtime, and hands each destination an `env` of services. The destinations live in UI/ScriptCenter/:
--   Landing (three columns), Gallery (grid + item details), Library (Grid / Switcher / List, folders, entries), Search (Grid / List + a
-- working Overview for the selected result). Every destination is ONE fixed-size page that fills the hub's viewport; lists scroll inside it.
-- ScriptBlox is an external, untrusted discovery provider. Results are never executed automatically; every Run is a button
-- that goes through jk.Security:Execute (see UI/ScriptCenter/Widgets.Run).
local ctx = ...
local Components = ctx.Require("UI/Components")
local Data = ctx.Require("UI/ScriptCenterData")
local Theme = ctx.Require("UI/ScriptCenter/Theme")
local Store = ctx.Require("UI/ScriptCenter/Store")
local Thumbnails = ctx.Require("UI/ScriptCenter/Thumbnails")
local Widgets = ctx.Require("UI/ScriptCenter/Widgets")
local Landing = ctx.Require("UI/ScriptCenter/Landing")
local Gallery = ctx.Require("UI/ScriptCenter/Gallery")
local Library = ctx.Require("UI/ScriptCenter/Library")
local Search = ctx.Require("UI/ScriptCenter/Search")

local Panel = {}
local DEFAULT_HEIGHT = 360
local MIN_HEIGHT = 240

-- Presentation modes never reset Query, Results, Selected, folder state or saved data: they only change how the same
-- collections are drawn.
local session = {
	Route = nil,
	Navigation = {},
	LibraryView = "Grid",
	SearchView = "Grid",
	Query = "",
	Page = 1,
	Results = {},
	TotalPages = 1,
	Loading = false,
	Error = nil,
	Key = "Any",
	Verified = "Any",
	Universal = "Any",
	Patched = "Any",
	Mode = "Any",
	Sort = "updatedAt",
	Selected = nil,
	Overview = false,
	GalleryItem = nil,
	SaveTarget = "uncategorized",
	DeleteConfirm = nil,
	FiltersOpen = false,
}

-- Navigation stack API: nested Library folders and entries push; Back pops.
function Panel.PushRoute(route)
	if type(route) ~= "string" or route == "" then
		return false
	end
	if session.Route ~= nil then
		table.insert(session.Navigation, session.Route)
	end
	session.Route = route
	session.DeleteConfirm = nil
	session.MenuFolder = nil
	return true
end

function Panel.Back()
	session.DeleteConfirm = nil
	session.MenuFolder = nil
	if #session.Navigation > 0 then
		session.Route = table.remove(session.Navigation)
		return true
	end
	session.Route = nil
	return true
end

function Panel.GoHome()
	session.Navigation = {}
	session.Route = nil
	session.DeleteConfirm = nil
	session.MenuFolder = nil
	return true
end

local function logWarn(jk, message)
	pcall(function()
		if jk and jk.Log and jk.Log.Warn then
			jk.Log:Warn("ScriptCenter", "%s", message)
		end
	end)
end

local function dispatch(stage, env)
	local route = session.Route
	if not route then
		Landing.Render(stage, env)
	elseif route == "Gallery" then
		Gallery.Render(stage, env)
	elseif route == "Library" then
		Library.Render(stage, env)
	elseif string.sub(route, 1, 14) == "LibraryFolder:" then
		Library.RenderFolder(stage, env, string.sub(route, 15))
	elseif string.sub(route, 1, 13) == "LibraryEntry:" then
		Library.RenderEntry(stage, env, string.sub(route, 14))
	elseif route == "Search Scripts" then
		Search.Render(stage, env)
	else
		Widgets.Empty(stage, "Section not available", "This destination has not been implemented yet.", { Fill = true })
	end
end

-- The page is exactly as tall as the hub's visible content area, so nothing needs scrolling around it. The scroll frame is
-- found from `parent`; when it is resized (header collapse, window resize) the page follows. The listener dies with the page.
local function bindViewport(parent, stage)
	local scroll = parent
	while scroll and not scroll:IsA("ScrollingFrame") do
		scroll = scroll.Parent
	end
	if not scroll then
		return
	end
	local padding = scroll:FindFirstChildOfClass("UIPadding")
	local function fit()
		local bottom = padding and padding.PaddingBottom.Offset or 0
		local height = math.floor(scroll.AbsoluteWindowSize.Y)
		if height > 0 then
			stage.Size = UDim2.new(1, -4, 0, math.max(MIN_HEIGHT, height - bottom - 2))
		end
	end
	local connection = scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(fit)
	stage.Destroying:Connect(function()
		connection:Disconnect()
	end)
	fit()
end

function Panel.Render(parent, jk, theme, opts)
	opts = opts or {}
	local rerender = opts.Rerender or function() end
	Theme.Bind(theme)
	local stage = Components.New("Frame", {
		Name = "ScriptCenterStage",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -4, 0, DEFAULT_HEIGHT),
		LayoutOrder = 1,
		Parent = parent,
	})
	bindViewport(parent, stage)

	local okStore, store = pcall(function()
		if session.Store == nil or session.StoreOwner ~= jk then
			session.Store = Store.new(jk, Data)
			session.StoreOwner = jk
		end
		return session.Store
	end)
	if not okStore then
		logWarn(jk, "library store failed: " .. tostring(store))
		Widgets.Empty(stage, "Script Center could not start", "The Script Library failed to load: " .. tostring(store), { Fill = true })
		return
	end
	if session.Thumbs == nil or session.ThumbsOwner ~= jk then
		local okThumbs, thumbs = pcall(Thumbnails.new, jk, Data)
		session.Thumbs = okThumbs and thumbs or false
		session.ThumbsOwner = jk
		if not okThumbs then
			logWarn(jk, "thumbnail resolver unavailable: " .. tostring(thumbs))
		end
	end

	local env = {
		jk = jk,
		session = session,
		store = store,
		thumbs = session.Thumbs or nil,
		rerender = rerender,
	}
	-- open: from the entrance into a top-level destination (clean Back stack)
	function env.open(target)
		session.Navigation = {}
		session.Route = target
		session.Overview = false
		session.GalleryItem = nil
		rerender()
	end
	function env.push(target)
		Panel.PushRoute(target)
		rerender()
	end
	function env.back()
		Panel.Back()
		rerender()
	end
	function env.home()
		Panel.GoHome()
		session.Overview = false
		session.GalleryItem = nil
		rerender()
	end
	-- jump: breadcrumb navigation; trail lists the ancestors Back should return through
	function env.jump(target, trail)
		session.Navigation = trail or {}
		session.Route = target
		session.DeleteConfirm = nil
		session.MenuFolder = nil
		rerender()
	end

	local ok, err = pcall(dispatch, stage, env)
	if not ok then
		logWarn(jk, "render failed: " .. tostring(err))
		for _, child in ipairs(stage:GetChildren()) do
			child:Destroy()
		end
		Widgets.Empty(stage, "This view could not be drawn", tostring(err), {
			Fill = true,
			Tone = "Warning",
			Action = { Text = "Back to Script Center", OnClick = function()
				env.home()
			end },
		})
	end
end

return Panel
