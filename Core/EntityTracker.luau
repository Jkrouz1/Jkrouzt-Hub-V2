-- Core/EntityTracker: bounded discovery of world instances (Models / BaseParts) that match a selector list.
-- Pure logic with injected hooks (no Roblox globals), so it is unit-tested with fake instances.
--   * every match is tracked (duplicates included), never just the first
--   * new matches are found through Consider (wire to DescendantAdded); departures through Drop (DescendantRemoving)
--   * Rescan reconciles against the real tree: adds missed matches, drops destroyed / renamed / no-longer-matching ones
--   * hard cap on tracked instances; when a Model is tracked, its own matching parts are not tracked a second time
local ctx = ...
local Targets = ctx.Require("Core/EntityTargets")

local Tracker = {}
Tracker.__index = Tracker
Tracker.DEFAULT_CAP = 48

-- opts = { Root, Players (GetPlayerFromCharacter), Cap, Eligible(instance)->bool, OnAdd(instance, selector), OnRemove(instance) }
function Tracker.new(opts)
	opts = type(opts) == "table" and opts or {}
	local cap = tonumber(opts.Cap) or Tracker.DEFAULT_CAP
	cap = math.floor(cap)
	if cap < 1 then cap = Tracker.DEFAULT_CAP end
	return setmetatable({
		_root = opts.Root, _players = opts.Players, _cap = math.min(cap, 256),
		_eligible = opts.Eligible, _onAdd = opts.OnAdd, _onRemove = opts.OnRemove,
		_selectors = {}, _mode = "Exact", Tracked = {}, Count = 0, Truncated = false,
	}, Tracker)
end

local function candidateKind(instance)
	return instance:IsA("Model") or instance:IsA("BasePart")
end

function Tracker:_owner(instance)
	if self._players and instance:IsA("Model") then return self._players:GetPlayerFromCharacter(instance) end
	return nil
end

-- Does this instance qualify right now (ignores the cap and duplicates)?
function Tracker:Qualifies(instance)
	if #self._selectors == 0 or not candidateKind(instance) then return false end
	if not self._root or not instance:IsDescendantOf(self._root) then return false end
	local owner = self:_owner(instance)
	if owner ~= nil then return false end -- player characters belong to the player tracker
	if self._eligible and not self._eligible(instance) then return false end
	return Targets.MatchesAny(self._selectors, instance, owner, self._mode) ~= nil
end

local function insideTracked(self, instance)
	local node = instance.Parent
	while node do
		if self.Tracked[node] then return true end
		node = node.Parent
	end
	return false
end

function Tracker:_add(instance)
	if self.Tracked[instance] then return false end
	if self.Count >= self._cap then self.Truncated = true; return false end
	self.Tracked[instance] = true
	self.Count = self.Count + 1
	if self._onAdd then self._onAdd(instance) end
	return true
end

function Tracker:Drop(instance)
	if not self.Tracked[instance] then return false end
	self.Tracked[instance] = nil
	self.Count = math.max(0, self.Count - 1)
	if self._onRemove then self._onRemove(instance) end
	return true
end

-- Remove a departed subtree as one logical unit. DescendantRemoving may report
-- an ancestor while tracked descendants are still present in the registry.
function Tracker:DropSubtree(instance)
	if not instance then return 0 end
	local removed = 0
	for tracked in pairs(table.clone(self.Tracked)) do
		local inside = tracked == instance
		if not inside then
			local ok, result = pcall(function() return tracked:IsDescendantOf(instance) end)
			inside = ok and result
		end
		if inside and self:Drop(tracked) then removed = removed + 1 end
	end
	return removed
end

-- A matching instance appeared (or may have changed). Cheap: one qualification check.
function Tracker:Consider(instance)
	if self.Tracked[instance] or not self:Qualifies(instance) or insideTracked(self, instance) then return false end
	local added = self:_add(instance)
	if added and instance:IsA("Model") then
		-- parts that were tracked on their own are now covered by their Model
		for tracked in pairs(table.clone(self.Tracked)) do
			if tracked ~= instance and tracked:IsA("BasePart") and tracked:IsDescendantOf(instance) then self:Drop(tracked) end
		end
	end
	return added
end

function Tracker:Clear()
	for instance in pairs(table.clone(self.Tracked)) do self:Drop(instance) end
	self.Truncated = false
end

-- Replace the selector list / match mode. Anything that no longer matches is dropped by the Rescan that follows.
function Tracker:SetTargets(selectors, mode)
	self._selectors = type(selectors) == "table" and selectors or {}
	self._mode = mode == "Contains" and "Contains" or "Exact"
	self:Rescan()
end

-- Reconcile with the actual tree. Returns { Added, Removed } counts.
function Tracker:Rescan()
	local added, removed = 0, 0
	self.Truncated = false
	local desired = {}
	if #self._selectors > 0 and self._root then
		local list = Targets.ResolveAll(self._selectors, self._root, {
			Players = self._players, Mode = self._mode, Limit = self._cap * 4,
			Filter = function(instance) return candidateKind(instance) and (not self._eligible or self._eligible(instance)) end,
		})
		local desiredSet = {}
		for _, instance in ipairs(list) do
			if self:_owner(instance) == nil then
				local covered = false
				local node = instance.Parent
				while node do
					if desiredSet[node] then covered = true break end
					node = node.Parent
				end
				if not covered then
					desiredSet[instance] = true
					desired[#desired + 1] = instance
				end
			end
		end
		for instance in pairs(table.clone(self.Tracked)) do
			if not desiredSet[instance] then self:Drop(instance); removed = removed + 1 end
		end
	else
		for instance in pairs(table.clone(self.Tracked)) do self:Drop(instance); removed = removed + 1 end
	end
	for _, instance in ipairs(desired) do
		if self:_add(instance) then added = added + 1 end
	end
	return { Added = added, Removed = removed }
end

return Tracker
