-- UI/NavigationView: renderer-facing adapter for Bootstrap's shared jk.Nav model.
-- It derives no preferences or registry state; Core/Navigation remains the source of truth.
local NavigationView = {}

function NavigationView.Build(jk, style)
	assert(type(jk) == "table" and type(jk.Nav) == "function", "Bootstrap navigation API is unavailable")
	local model = jk.Nav(style)
	assert(type(model) == "table" and type(model.Visible) == "table" and type(model.Entries) == "table", "jk.Nav returned an invalid navigation model")
	return model
end

function NavigationView.Entries(model)
	local out, seen = {}, {}
	for _, entry in ipairs(model.Visible or {}) do
		if (entry.Kind == "home" or entry.Kind == "category" or entry.Kind == "settings") and not seen[entry.Id] then
			seen[entry.Id] = true
			out[#out + 1] = entry
		end
	end
	return out
end

function NavigationView.Categories(model)
	local out, seen = {}, {}
	for _, entry in ipairs(model.Visible or {}) do
		if (entry.Kind == "category" and type(entry.Category) == "string" or entry.Kind == "plugin") and not seen[entry.Id] then
			seen[entry.Id] = true
			if entry.Kind == "plugin" and entry.Category == nil then entry.Category = entry.Name end
			out[#out + 1] = entry
		end
	end
	return out
end

function NavigationView.Category(model, category)
	for _, entry in ipairs(model.Entries or {}) do
		if (entry.Kind == "category" and (entry.Category == category or entry.Id == "core." .. tostring(category):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")))
			or (entry.Kind == "plugin" and (entry.Category == category or entry.Name == category)) then
			return entry
		end
	end
	return nil
end

function NavigationView.FeatureVisible(model, info)
	if type(info) ~= "table" or info.Hidden or info.Type ~= "Feature" or type(info.Category) ~= "string" then
		return false
	end
	local entry = NavigationView.Category(model, info.Category)
	return entry ~= nil and entry.Visible == true
end

-- `runtime.ui.page` remains the existing Home/Settings/Category:<name> format.
-- Return Home for stale, hidden, or unavailable category pages.
function NavigationView.ResolvePage(model, savedPage)
	if savedPage == "Home" then return "Home", false end
	if savedPage == "Settings" then return "Settings", false end
	if type(savedPage) == "string" then
		local category = savedPage:match("^Category:(.+)$")
		if category then
			local entry = NavigationView.Category(model, category)
			if entry and entry.Visible then return category, false end
		end
	end
	return "Home", true
end

return NavigationView
