-- Core/EntityTargets: shared, pure target-resolution semantics for Hitbox and ESP (no Roblox globals; instances are duck-typed).
--
-- A selector identifies WHICH entities a feature applies to. It is never "the first match": every instance that satisfies the
-- selector is a target, including every duplicate of the same name or full name, and instances spawned later.
--   player:<UserId>     the character owned by that player
--   model:<FullName>    every Model whose GetFullName() equals FullName (duplicates share a full name)   [Hitbox dropdown format]
--   name:<Name>         every instance whose Name matches (mode Exact = case-insensitive equality, Contains = substring)
--   <Name>              shorthand for name:<Name>
-- Hitbox and ESP both go through MatchesAny, so their targeting cannot drift apart. What each feature DOES with a match
-- (resizing parts vs. drawing overlays) stays in the feature.
local Targets = {}

Targets.MAX_SELECTORS = 16
Targets.MAX_TOKEN = 120
Targets.MODES = { "Exact", "Contains" }

local function trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Parses one selector string. Returns a selector table or nil when the text is empty/malformed.
function Targets.Parse(value)
	if type(value) ~= "string" then return nil end
	local text = trim(value)
	if text == "" or #text > Targets.MAX_TOKEN then return nil end
	local prefix, rest = text:match("^(%a+):(.*)$")
	prefix = prefix and prefix:lower() or nil
	if prefix == "player" then
		local id = tonumber(trim(rest))
		if not id or id < 0 or id ~= math.floor(id) then return nil end
		return { Kind = "player", UserId = id, Key = "player:" .. string.format("%d", id) }
	elseif prefix == "model" then
		rest = trim(rest)
		if rest == "" then return nil end
		return { Kind = "model", FullName = rest, Key = "model:" .. rest }
	elseif prefix == "name" then
		rest = trim(rest)
		if rest == "" then return nil end
		return { Kind = "name", Name = rest, Key = "name:" .. rest }
	end
	return { Kind = "name", Name = text, Key = "name:" .. text }
end

-- Parses a list written as "Zombie, model:Workspace.Mobs.Boss, player:123" (comma or newline separated).
-- Duplicates are dropped and the list is capped, so a pasted blob can never create unbounded work.
function Targets.ParseList(text)
	local out, seen = {}, {}
	if type(text) ~= "string" then return out end
	for token in (text .. ","):gmatch("([^,\n]*)[,\n]") do
		local selector = Targets.Parse(token)
		if selector and not seen[selector.Key] then
			seen[selector.Key] = true
			out[#out + 1] = selector
			if #out >= Targets.MAX_SELECTORS then break end
		end
	end
	return out
end

-- Canonical text for a selector list (round-trips through ParseList). Returns "" if it would not fit the persisted-string limit.
function Targets.Join(selectors, limit)
	local keys = {}
	for _, selector in ipairs(selectors) do keys[#keys + 1] = selector.Key end
	local text = table.concat(keys, ", ")
	if #text > (limit or 200) then return nil end
	return text
end

-- Adds a selector (string or table) to a list text; returns the new text, or (nil, reason) when full / invalid / too long.
function Targets.Append(text, value)
	local selector = type(value) == "table" and value or Targets.Parse(value)
	if not selector then return nil, "invalid target" end
	local list = Targets.ParseList(text)
	for _, existing in ipairs(list) do
		if existing.Key == selector.Key then return Targets.Join(list) end
	end
	if #list >= Targets.MAX_SELECTORS then return nil, "target list is full" end
	list[#list + 1] = selector
	local joined = Targets.Join(list)
	if not joined then return nil, "target list is too long" end
	return joined
end

function Targets.Remove(text, key)
	local out = {}
	for _, selector in ipairs(Targets.ParseList(text)) do
		if selector.Key ~= key then out[#out + 1] = selector end
	end
	return Targets.Join(out) or ""
end

function Targets.NameMatches(pattern, name, mode)
	local a, b = string.lower(tostring(pattern)), string.lower(tostring(name))
	if mode == "Contains" then return b:find(a, 1, true) ~= nil end
	return a == b
end

-- Identity string for the dropdown/saved value of an instance (same format Hitbox has always stored).
function Targets.Identity(instance, owner)
	if owner then return "player:" .. string.format("%d", owner.UserId) end
	return "model:" .. instance:GetFullName()
end

-- Does one selector match this instance? owner = the Player whose character this is (or nil).
function Targets.Matches(selector, instance, owner, mode)
	local kind = selector.Kind
	if kind == "player" then
		return owner ~= nil and owner.UserId == selector.UserId
	elseif kind == "model" then
		return instance:GetFullName() == selector.FullName
	elseif kind == "name" then
		return Targets.NameMatches(selector.Name, instance.Name, mode)
	end
	return false
end

-- First selector in the list that matches, or nil. A list with several selectors matches the union of their targets.
function Targets.MatchesAny(selectors, instance, owner, mode)
	for _, selector in ipairs(selectors) do
		if Targets.Matches(selector, instance, owner, mode) then return selector end
	end
	return nil
end

-- Every instance under `root` that passes opts.Filter(instance) and matches any selector.
--   opts = { Filter = function(instance) -> boolean, Players = service with GetPlayerFromCharacter, Mode = "Exact"|"Contains", Limit = n }
-- Returns (list, set). Order follows GetDescendants, so it is deterministic for a given tree.
function Targets.ResolveAll(selectors, root, opts)
	opts = opts or {}
	local list, set = {}, {}
	if #selectors == 0 or not root then return list, set end
	local limit = opts.Limit or 256
	for _, instance in ipairs(root:GetDescendants()) do
		if not opts.Filter or opts.Filter(instance) then
			local owner = opts.Players and instance:IsA("Model") and opts.Players:GetPlayerFromCharacter(instance) or nil
			if Targets.MatchesAny(selectors, instance, owner, opts.Mode) then
				list[#list + 1] = instance
				set[instance] = true
				if #list >= limit then break end
			end
		end
	end
	return list, set
end

return Targets
