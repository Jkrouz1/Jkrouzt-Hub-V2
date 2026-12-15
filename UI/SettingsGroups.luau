-- UI/SettingsGroups: shared Settings category names and top-level layout grouping.
local Groups = {}

Groups.List = { "General", "Notifications", "Appearance", "Security", "Navigation", "Plugins", "About" }

local function contains(range, order)
	return type(range) == "table" and type(range[1]) == "number" and type(range[2]) == "number"
		and order >= range[1] and order <= range[2]
end

function Groups.Resolve(order, ranges)
	if type(order) ~= "number" or type(ranges) ~= "table" then return nil end
	for _, name in ipairs(Groups.List) do
		local range = ranges[name]
		if contains(range, order) then return name end
		if type(range) == "table" then
			for _, segment in ipairs(range) do
				if contains(segment, order) then return name end
			end
		end
	end
	return nil
end

-- LayoutOrder belongs to GuiObject. UIPadding and UIListLayout are direct ScrollingFrame
-- children too, so filter by class before reading the property.
function Groups.Assign(children, excluded, ranges)
	local assignments = {}
	for _, child in ipairs(children or {}) do
		if child ~= excluded and type(child.IsA) == "function" and child:IsA("GuiObject") then
			local group = Groups.Resolve(child.LayoutOrder, ranges)
			if group then assignments[child] = group end
		end
	end
	return assignments
end

function Groups.Apply(children, selected, groupOf, excluded)
	for _, child in ipairs(children or {}) do
		if child ~= excluded and type(child.IsA) == "function" and child:IsA("GuiObject") then
			-- Unassigned settings controls must not leak into whichever category is open.
			child.Visible = groupOf[child] == selected
		end
	end
end

return Groups
