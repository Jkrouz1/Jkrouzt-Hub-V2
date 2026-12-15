-- Core/AimDetect: game-wide auto-detect for the aimbot (shoot remotes, fire buttons) and the optional silent-aim hooks.
--
-- Detection is passive and best-effort:
--   * remotes   name-scored scan of ReplicatedStorage, the Backpack and the character (chunked, never blocks a frame)
--   * learned   a remote called by the game's own scripts inside a shot window, with an aim-like argument, while a tool is held
--   * buttons   visible GUI buttons whose name or text looks like fire/shoot/attack (mobile fire buttons, click-to-shoot UIs)
-- Silent aim rewrites only aim-like data (rays, aim positions, target instances) and only inside a shot window.
-- The metamethod hooks are installed once per executor session; after Stop the handlers are cleared and every hook is a passthrough.
local ctx = ...

local Detect = {}
Detect.__index = Detect

local SHOOT_WORDS = {
	shoot = 5, fire = 5, hitscan = 5, hitreg = 5, bullet = 4, shot = 4, damage = 4, projectile = 4, gun = 3, weapon = 3,
	attack = 3, hit = 3, raycast = 3, melee = 2, swing = 2, punch = 2, stab = 2, blast = 2, cast = 1,
}
local BLOCK_WORDS = {
	chat = true, gui = true, ui = true, equip = true, unequip = true, reload = true, sound = true, effect = true, vfx = true,
	inventory = true, shop = true, buy = true, sell = true, setting = true, settings = true, data = true, leaderboard = true,
	purchase = true, gift = true, emote = true, animation = true, cosmetic = true, skin = true, music = true, camera = true,
	notification = true, tween = true, admin = true, log = true, report = true, analytics = true, ping = true, teleport = true,
}
local MAX_REMOTES = 24
local MAX_LEARNED = 8

-- Passive, name-based compatibility heuristic: looks for names commonly associated with monitoring, kick/ban,
-- or reporting systems. Names are weak signals, not proof; false positives and false negatives are expected.
-- Results only inform the existing hooking-consent gate in Core/AimEngine.
local ANTICHEAT_WORDS = {
	anticheat = 6, ["anti_cheat"] = 6, ["anti-cheat"] = 6, exploit = 4, exploiter = 5, cheat = 3, cheater = 4,
	kick = 3, ban = 3, banned = 3, report = 2, flagged = 3, flag = 1, suspicious = 3, watchdog = 3, guard = 2,
	security = 2, secure = 1, moderation = 2, sentinel = 3, byfron = 6, hyperion = 4, integrity = 2,
}

local IsA, FindFirstChildOfClass = game.IsA, game.FindFirstChildOfClass
-- Inside hooks only plain function calls are used: a method call on an Instance or vector could change the namecall method.
local function dot(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end

-- Splits "FireGunEvent", "shoot_remote" or "HitRemote2" into lower-case tokens.
local function tokens(name)
	local list = {}
	local spaced = tostring(name):gsub("(%l)(%u)", "%1 %2"):gsub("[^%w]", " ")
	for word in spaced:gmatch("%S+") do list[#list + 1] = word:lower() end
	return list
end

function Detect.ScoreName(name)
	local score = 0
	for _, token in ipairs(tokens(name)) do
		if BLOCK_WORDS[token] then return 0 end
		score += SHOOT_WORDS[token] or 0
		if SHOOT_WORDS[token] == nil and #token >= 6 then
			for word, value in pairs(SHOOT_WORDS) do
				if #word >= 4 and token:find(word, 1, true) then score += value - 1 end
			end
		end
	end
	return score
end

function Detect.new(env)
	local jk = env.Jkrouzt
	return setmetatable({
		Jk = jk, Scope = env.Scope, Log = env.Log,
		Remotes = {}, RemoteSet = {}, Learned = {}, LearnedCount = 0, FireButton = nil, FireButtonScore = 0, AntiCheatHits = {},
		Scanning = false, LastScan = 0, HooksInstalled = false, Shared = nil,
	}, Detect)
end

local function isRemote(instance)
	return IsA(instance, "RemoteEvent") or IsA(instance, "RemoteFunction") or IsA(instance, "UnreliableRemoteEvent")
end

function Detect:ScanRemotes()
	local players = self.Jk.Services.Players
	local localPlayer = players and players.LocalPlayer
	local roots = {}
	local storage = self.Jk.Services.ReplicatedStorage
	if storage then roots[#roots + 1] = storage end
	if localPlayer then
		local backpack = localPlayer:FindFirstChildOfClass("Backpack")
		if backpack then roots[#roots + 1] = backpack end
		if localPlayer.Character then roots[#roots + 1] = localPlayer.Character end
	end
	local found, set, seen = {}, {}, 0
	for _, root in ipairs(roots) do
		local okList, descendants = pcall(root.GetDescendants, root)
		if okList then
			for _, instance in ipairs(descendants) do
				seen += 1
				if seen % 300 == 0 then task.wait() end
				if isRemote(instance) then
					local score = Detect.ScoreName(instance.Name)
					if score == 0 and instance.Parent then score = math.floor(Detect.ScoreName(instance.Parent.Name) * 0.6) end
					if score >= 3 then
						found[#found + 1] = { Remote = instance, Score = score }
						set[instance] = score
					end
				end
			end
		end
	end
	table.sort(found, function(a, b) return a.Score > b.Score end)
	for index = #found, MAX_REMOTES + 1, -1 do
		set[found[index].Remote] = nil
		found[index] = nil
	end
	self.Remotes, self.RemoteSet = found, set
	return #found
end

function Detect:ScanButtons()
	local players = self.Jk.Services.Players
	local localPlayer = players and players.LocalPlayer
	local playerGui = localPlayer and localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return false end
	local best, bestScore, seen = nil, 0, 0
	local okList, descendants = pcall(playerGui.GetDescendants, playerGui)
	if not okList then return false end
	for _, instance in ipairs(descendants) do
		seen += 1
		if seen % 400 == 0 then task.wait() end
		if IsA(instance, "GuiButton") and instance.Visible and instance.AbsoluteSize.X > 8 then
			local gui = instance:FindFirstAncestorOfClass("ScreenGui")
			if not (gui and gui.Name:sub(1, 7) == "Jkrouzt") then
				local score = Detect.ScoreName(instance.Name)
				if IsA(instance, "TextButton") then score = math.max(score, Detect.ScoreName(instance.Text)) end
				if score > bestScore then best, bestScore = instance, score end
			end
		end
	end
	if bestScore >= 4 then
		self.FireButton, self.FireButtonScore = best, bestScore
	else
		self.FireButton, self.FireButtonScore = nil, 0
	end
	return self.FireButton ~= nil
end

-- Runs both scans without blocking the caller. onDone(remoteCount, hasButton) runs on the same thread afterwards.
function Detect:Scan(onDone)
	if self.Scanning then return false end
	self.Scanning = true
	self.Scope:Spawn(function()
		local ok, count = pcall(function() return self:ScanRemotes() end)
		local okButton, hasButton = pcall(function() return self:ScanButtons() end)
		pcall(function() self:ScanAntiCheat() end)
		self.Scanning = false
		self.LastScan = os.clock()
		if onDone then onDone(ok and count or 0, okButton and hasButton or false) end
	end)
	return true
end

function Detect:IsShootRemote(remote)
	return self.RemoteSet[remote] ~= nil or self.Learned[remote] == true
end

function Detect:Learn(remote)
	if self.Learned[remote] or self.LearnedCount >= MAX_LEARNED then return false end
	if Detect.ScoreName(remote.Name) == 0 and BLOCK_WORDS[remote.Name:lower()] then return false end
	self.Learned[remote] = true
	self.LearnedCount += 1
	return true
end

function Detect:Summary()
	local learned = self.LearnedCount
	return string.format("%d remote%s, %d learned, fire button: %s", #self.Remotes, #self.Remotes == 1 and "" or "s", learned, self.FireButton and "yes" or "no")
end

-- Presses the detected fire button. Returns true when a click was delivered.
function Detect:ClickFireButton(vim)
	local button = self.FireButton
	if not button or not button.Parent or not button.Visible then self.FireButton = nil; return false end
	local hooking = self.Jk.Capabilities and self.Jk.Capabilities:Get("Hooking")
	if hooking and hooking:Has("firesignal") then
		local okA = hooking:Invoke("FireSignal", button.MouseButton1Down)
		local okB = hooking:Invoke("FireSignal", button.MouseButton1Click)
		local okC = hooking:Invoke("FireSignal", button.Activated)
		hooking:Invoke("FireSignal", button.MouseButton1Up)
		if okA or okB or okC then return true end
	end
	if vim then
		local center = button.AbsolutePosition + button.AbsoluteSize / 2
		local inset = self.Jk.Services.GuiService and self.Jk.Services.GuiService:GetGuiInset() or Vector2.zero
		local x, y = center.X + inset.X, center.Y + inset.Y
		local ok = pcall(function()
			vim:SendMouseButtonEvent(x, y, 0, true, game, 0)
			vim:SendMouseButtonEvent(x, y, 0, false, game, 0)
		end)
		return ok
	end
	return false
end


function Detect:ScanAntiCheat()
	local roots = {}
	local storage = self.Jk.Services.ReplicatedStorage
	if storage then roots[#roots + 1] = storage end
	local lighting = self.Jk.Services.Lighting
	if lighting then roots[#roots + 1] = lighting end
	local sss = self.Jk.Services.ServerScriptService
	if sss then roots[#roots + 1] = sss end
	local hits, seen = {}, 0
	for _, root in ipairs(roots) do
		local okList, descendants = pcall(root.GetDescendants, root)
		if okList then
			for _, instance in ipairs(descendants) do
				seen += 1
				if seen % 400 == 0 then task.wait() end
				local score = 0
				for _, token in ipairs(tokens(instance.Name)) do score += ANTICHEAT_WORDS[token] or 0 end
				if score >= 4 then hits[#hits + 1] = { Name = instance.Name, Score = score } end
				if #hits >= 12 then break end
			end
		end
		if #hits >= 12 then break end
	end
	table.sort(hits, function(a, b) return a.Score > b.Score end)
	self.AntiCheatHits = hits
	return hits
end

function Detect:AntiCheatSummary()
	local hits = self.AntiCheatHits or {}
	if #hits == 0 then return "nothing matched" end
	local names = {}
	for index = 1, math.min(3, #hits) do names[#names + 1] = hits[index].Name end
	return #hits .. " possible match" .. (#hits == 1 and "" or "es") .. ": " .. table.concat(names, ", ")
end

--------------------------------------------------------------------------------
-- Silent aim: argument rewriting + hooks
--------------------------------------------------------------------------------

-- The engine supplies: Aim (table: Active, Position, Part, Character, Humanoid, Origin), InShotWindow(), HasTool(), Method().
local function aimLike(vector, origin, aimDirection)
	local direction = vector - origin
	if direction.Magnitude < 1e-3 then return false end
	return dot(direction.Unit, aimDirection) > 0.5
end

local function rewriteValue(value, aim, localCharacter, depth)
	local kind = typeof(value)
	local origin = aim.Origin
	local toAim = aim.Position - origin
	if toAim.Magnitude < 1e-3 then return value, false end
	local aimDirection = toAim.Unit
	if kind == "Vector3" then
		local magnitude = value.Magnitude
		if magnitude > 0.95 and magnitude < 1.05 then
			if dot(value, aimDirection) > 0.5 then return aimDirection, true end
		elseif (value - origin).Magnitude > 8 and aimLike(value, origin, aimDirection) then
			return aim.Position, true
		end
	elseif kind == "CFrame" then
		local position = value.Position
		if (position - origin).Magnitude < 15 then
			if aimLike(position + value.LookVector * 10, position, aimDirection) then return CFrame.lookAt(position, aim.Position), true end
		elseif aimLike(position, origin, aimDirection) then
			return CFrame.new(aim.Position), true
		end
	elseif kind == "Ray" then
		local rayOrigin, rayDirection = value.Origin, value.Direction
		if rayDirection.Magnitude > 20 and aimLike(rayOrigin + rayDirection, rayOrigin, (aim.Position - rayOrigin).Unit) then
			local length = math.max(rayDirection.Magnitude, (aim.Position - rayOrigin).Magnitude * 1.05)
			return Ray.new(rayOrigin, (aim.Position - rayOrigin).Unit * length), true
		end
	elseif kind == "Instance" then
		if IsA(value, "BasePart") then
			local parent = value.Parent
			if parent and parent ~= localCharacter and parent ~= aim.Character and FindFirstChildOfClass(parent, "Humanoid") then
				return aim.Part, true
			end
		elseif IsA(value, "Humanoid") then
			if value.Parent ~= localCharacter and value.Parent ~= aim.Character and aim.Humanoid then return aim.Humanoid, true end
		end
	elseif kind == "table" and depth < 1 then
		local copy, changed = {}, false
		for key, inner in pairs(value) do
			local replaced, did = rewriteValue(inner, aim, localCharacter, depth + 1)
			copy[key] = replaced
			changed = changed or did
		end
		if changed then return copy, true end
	end
	return value, false
end

-- Returns a new packed argument table when anything was rewritten, otherwise nil.
local function rewriteArguments(aim, localCharacter, ...)
	local packed = table.pack(...)
	local changed = false
	for index = 1, packed.n do
		local replaced, did = rewriteValue(packed[index], aim, localCharacter, 0)
		if did then packed[index] = replaced; changed = true end
	end
	return changed and packed or nil
end

local function carriesAimData(localCharacter, ...)
	local packed = table.pack(...)
	for index = 1, packed.n do
		local kind = typeof(packed[index])
		if kind == "Vector3" or kind == "CFrame" or kind == "Ray" then return true end
		if kind == "Instance" and IsA(packed[index], "BasePart") then
			local parent = packed[index].Parent
			if parent and parent ~= localCharacter and FindFirstChildOfClass(parent, "Humanoid") then return true end
		end
	end
	return false
end

function Detect:InstallHooks(engine, wantMouse)
	if type(engine) ~= "table" or engine.Running ~= true or engine.Stopped == true then
		return false, "Aimbot engine is not running"
	end
	local hooking = self.Jk.Capabilities and self.Jk.Capabilities:Get("Hooking")
	if not hooking or not hooking:Has("hookmetamethod") or not hooking:Has("getnamecallmethod") then
		return false, "this executor has no hookmetamethod/getnamecallmethod"
	end
	local okFns, fns = hooking:Invoke("Functions")
	local okShared, shared = hooking:Invoke("Shared", "__JkrouztAimHooks")
	if not okFns or not okShared or type(shared) ~= "table" then return false, "shared executor environment unavailable" end
	self.Shared = shared
	if self.HooksInstalled then return true end

	-- The executor exposes one shared callback slot per metamethod. Do not silently
	-- replace a different live engine's owner: require that platform to stop first.
	local function claimable(ownerKey, callbackKey)
		local owner = shared[ownerKey]
		if owner == engine then return true end
		if owner ~= nil then
			if type(owner) ~= "table" or (owner.Running == true and owner.Stopped ~= true) then
				return false, "shared silent-hook callback is owned by another active or unverifiable Aimbot engine"
			end
			shared[ownerKey] = nil
			shared[callbackKey] = nil
		elseif shared[callbackKey] ~= nil then
			return false, "an existing shared silent-hook callback has no verifiable owner; restart the executor session before retrying"
		end
		return true
	end
	local canNamecall, namecallReason = claimable("NamecallOwner", "Namecall")
	if not canNamecall then return false, namecallReason end
	if wantMouse then
		local canIndex, indexReason = claimable("IndexOwner", "Index")
		if not canIndex then return false, indexReason end
	end

	local getMethod, setMethod, checkCaller = fns.getnamecallmethod, fns.setnamecallmethod, fns.checkcaller
	local workspaceRef = game:GetService("Workspace") -- the real object: a cloneref copy would never compare equal to the game's own reference
	local detect = self

	local function handler(target, method, ...)
		local aim = engine.Aim
		if not aim.Active or not engine:SilentEnabled() then return nil end
		if checkCaller and checkCaller() then return nil end
		if not engine:InShotWindow() then return nil end
		local localCharacter = engine.LocalCharacter
		local silentMethod = engine:SilentMethod()
		if method == "Raycast" or method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRayWithWhitelist" then
			if silentMethod == "Remote" or silentMethod == "Mouse" or not rawequal(target, workspaceRef) then return nil end
			local first = ...
			if method == "Raycast" then
				local _, direction = ...
				if typeof(first) ~= "Vector3" or typeof(direction) ~= "Vector3" then return nil end
				local minimum = engine:HasTool() and 60 or 150
				if direction.Magnitude < minimum or (first - aim.Origin).Magnitude > 30 then return nil end
				local toAim = aim.Position - first
				if toAim.Magnitude < 1e-3 or dot(toAim.Unit, direction.Unit) < 0.5 then return nil end
				local packed = table.pack(...)
				packed[2] = toAim.Unit * math.max(direction.Magnitude, toAim.Magnitude * 1.05)
				return packed
			end
			if typeof(first) ~= "Ray" or first.Direction.Magnitude < (engine:HasTool() and 60 or 150) then return nil end
			if (first.Origin - aim.Origin).Magnitude > 30 then return nil end
			local replaced, did = rewriteValue(first, aim, localCharacter, 0)
			if not did then return nil end
			local packed = table.pack(...)
			packed[1] = replaced
			return packed
		elseif method == "FireServer" or method == "InvokeServer" then
			if silentMethod == "Raycast" or silentMethod == "Mouse" then return nil end
			local classOk = IsA(target, "RemoteEvent") or IsA(target, "RemoteFunction") or IsA(target, "UnreliableRemoteEvent")
			if not classOk then return nil end
			if not detect:IsShootRemote(target) then
				if engine:LearningEnabled() and engine:HasTool() and carriesAimData(localCharacter, ...) then
					if detect:Learn(target) then engine:OnLearned(target) end
				end
				if not detect:IsShootRemote(target) then return nil end
			end
			return rewriteArguments(aim, localCharacter, ...)
		end
		return nil
	end

	-- Only one live engine may own the shared callback slots at a time. Preserve
	-- a predecessor only when it is not this same engine's previous callback.
	local previousNamecall
	if shared.NamecallOwner ~= engine then
		previousNamecall = shared.Namecall
	end
	local namecallActive = true
	local namecallCallback
	namecallCallback = function(target, method, ...)
		if namecallActive then
			local ok, result = pcall(handler, target, method, ...)
			if ok then return result end
			return nil
		end
		if previousNamecall then
			local ok, result = pcall(previousNamecall, target, method, ...)
			if ok then return result end
		end
		return nil
	end
	shared.Namecall = namecallCallback
	shared.NamecallOwner = engine
	if not shared.NamecallInstalled then
		local old
		local okHook, previous = hooking:Invoke("Hook", game, "__namecall", function(target, ...)
			local run = shared.Namecall
			if run ~= nil and old ~= nil then
				local method = getMethod()
				local packed = run(target, method, ...)
				if setMethod then setMethod(method) end
				if packed then return old(target, table.unpack(packed, 1, packed.n)) end
			end
			return old(target, ...)
		end)
		if not okHook or type(previous) ~= "function" then
			namecallActive = false
			if shared.Namecall == namecallCallback then
				shared.Namecall = previousNamecall
				if shared.NamecallOwner == engine then shared.NamecallOwner = nil end
			end
			return false, "namecall hook failed: " .. tostring(previous)
		end
		old = previous
		shared.NamecallInstalled = true
	end

	local previousIndex, indexCallback, indexActive
	if wantMouse then
		local mouse = engine.Mouse
		if shared.IndexOwner ~= engine then
			previousIndex = shared.Index
		end
		indexActive = true
		indexCallback = function(target, key)
			if indexActive then
				local aim = engine.Aim
				if aim.Active and engine:SilentEnabled() and engine:SilentMethod() == "Mouse"
					and rawequal(target, mouse) and not (checkCaller and checkCaller())
					and engine:InShotWindow() then
					if key == "Hit" then return true, CFrame.new(aim.Position) end
					if key == "Target" then return true, aim.Part end
					if key == "UnitRay" then return true, Ray.new(aim.Origin, (aim.Position - aim.Origin).Unit) end
				end
				return false
			end
			if previousIndex then
				local ok, use, value = pcall(previousIndex, target, key)
				if ok and use then return true, value end
			end
			return false
		end
		shared.Index = indexCallback
		shared.IndexOwner = engine
		if not shared.IndexInstalled then
			local oldIndex
			local okIndex, previousIndexHook = hooking:Invoke("Hook", game, "__index", function(target, key)
				if (key == "Hit" or key == "Target" or key == "UnitRay") and oldIndex ~= nil then
					local run = shared.Index
					if run ~= nil then
						local ok, use, value = pcall(run, target, key)
						if ok and use then return value end
					end
				end
				return oldIndex(target, key)
			end)
			if okIndex and type(previousIndexHook) == "function" then
				oldIndex = previousIndexHook
				shared.IndexInstalled = true
			else
				-- Mouse mode depends on __index. Do not report a successful setup
				-- with only the namecall half installed; release both callback slots
				-- so the engine can retry cleanly after the underlying issue is fixed.
				indexActive = false
				if shared.Index == indexCallback then
					shared.Index = previousIndex
					if shared.IndexOwner == engine then shared.IndexOwner = nil end
				end
				namecallActive = false
				if shared.Namecall == namecallCallback then
					shared.Namecall = previousNamecall
					if shared.NamecallOwner == engine then shared.NamecallOwner = nil end
				end
				return false, "index hook failed: " .. tostring(previousIndexHook)
			end
		end
	end

	self.HooksInstalled = true
	self.Scope:OnCleanup(function()
		namecallActive = false
		if shared.Namecall == namecallCallback then
			shared.Namecall = previousNamecall
			if shared.NamecallOwner == engine then shared.NamecallOwner = nil end
		end
		if indexCallback then
			indexActive = false
			if shared.Index == indexCallback then
				shared.Index = previousIndex
				if shared.IndexOwner == engine then shared.IndexOwner = nil end
			end
		end
		self.HooksInstalled = false
	end)
	return true
end

return Detect
