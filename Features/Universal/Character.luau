-- Features/Universal/Character: movement and character modules. Public runtime API only.
-- Convention: value-driven modules (sliders) are always on; leaving a slider at its default hands control back to the game.
local ctx = ...
local Scope = ctx.Require("Core/Lifecycle").Scope
local FlightController = ctx.Require("Core/FlightController")
local Targets = ctx.Require("Core/EntityTargets")
local InvisibleController = ctx.Require("Core/InvisibleController")

local function readNumber(jk, path, default, min, max)
	local value = tonumber(jk.State:Get(path))
	if not value or value ~= value then
		value = default
	end
	return math.clamp(value, min, max)
end

-- Calls callback(humanoid, characterScope) for the current and every future character.
-- The character scope is destroyed on respawn or when the module stops.
local function eachHumanoid(env, callback)
	local jk, scope = env.Jkrouzt, env.Scope
	local player = jk.Services.Players and jk.Services.Players.LocalPlayer
	if not player then
		error("LocalPlayer unavailable", 0)
	end
	local current
	local function attach(character)
		if current then
			current:Destroy()
		end
		local characterScope = Scope.new(env.Name .. "/Character", jk.Log)
		current = characterScope
		scope:Spawn(function()
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and current == characterScope then
				callback(humanoid, characterScope)
			end
		end)
	end
	scope:OnCleanup(function()
		if current then
			current:Destroy()
			current = nil
		end
	end)
	scope:Connect(player.CharacterAdded, attach)
	if player.Character then
		attach(player.Character)
	end
end


-- TeleportToPlayer lives here (not in Server): it repositions the local character. Name, state and UI are unchanged.
local tpJk
local function bindTeleport(env) tpJk = env.Jkrouzt end
local function teleportNotify(title, text, level)
	if tpJk and tpJk.UI then tpJk.UI:Notify(title, text, level or "Info", 5) end
end
local function teleportPlayerNames()
	local names = {}
	local players = tpJk and tpJk.Services.Players
	if players then
		for _, player in ipairs(players:GetPlayers()) do
			if player ~= players.LocalPlayer then names[#names + 1] = player.Name end
		end
	end
	table.sort(names)
	return names
end
local function teleportTo(name)
	local target = tpJk.Services.Players:FindFirstChild(name)
	local character = tpJk.Services.Players.LocalPlayer.Character
	local mine = character and character:FindFirstChild("HumanoidRootPart")
	local theirs = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
	if mine and theirs then
		mine.CFrame = theirs.CFrame * CFrame.new(0, 0, 3)
	else
		teleportNotify("Teleport", name .. " is not available", "Warn")
	end
end

local function statModule(spec)
	return {
		Name = spec.Name,
		Description = spec.Description,
		Category = "Character",
		Type = "Feature",
		DefaultState = true,
		UI = {
			Control = "Slider",
			StatePath = spec.Path,
			Value = spec.Default,
			Minimum = spec.Default,
			Maximum = spec.Max,
			Step = 1,
			Width = 132,
		},
		Start = function(env)
			local jk = env.Jkrouzt
			eachHumanoid(env, function(humanoid, characterScope)
				local modified = false
				local function apply()
					local value = readNumber(jk, spec.Path, spec.Default, spec.Default, spec.Max)
					if value == spec.Default then
						if modified then
							modified = false
							pcall(spec.Write, humanoid, spec.Default)
						end
					else
						modified = true
						if humanoid[spec.Property] ~= value then
							pcall(spec.Write, humanoid, value)
						end
					end
				end
				apply()
				characterScope:Connect(humanoid:GetPropertyChangedSignal(spec.Property), apply)
				characterScope:Subscribe(jk.State, spec.Path, apply)
				characterScope:OnCleanup(function()
					if modified then
						pcall(spec.Write, humanoid, spec.Default)
					end
				end)
			end)
		end,
	}
end

return {
	statModule({
		Name = "WalkSpeed",
		Description = "Walk speed multiplier slider (default hands control back)",
		Path = "settings.character.walkSpeed",
		Property = "WalkSpeed",
		Default = 16,
		Max = 200,
		Write = function(humanoid, value)
			humanoid.WalkSpeed = value
		end,
	}),
	statModule({
		Name = "JumpPower",
		Description = "Jump power slider (default hands control back)",
		Path = "settings.character.jumpPower",
		Property = "JumpPower",
		Default = 50,
		Max = 250,
		Write = function(humanoid, value)
			humanoid.UseJumpPower = true
			humanoid.JumpPower = value
		end,
	}),
	{
		Name = "InfiniteJump",
		Description = "Jump again while airborne",
		Category = "Character",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player = jk.Services.Players.LocalPlayer
			scope:Connect(jk.Services.UserInputService.JumpRequest, function()
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				end
			end)
		end,
	},
	{
		Name = "Noclip",
		Description = "Walk through walls and objects",
		Category = "Character",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player = jk.Services.Players.LocalPlayer
			local changed = {}
			scope:Connect(jk.Services.RunService.Stepped, function()
				local character = player.Character
				if not character then
					return
				end
				for _, part in ipairs(character:GetDescendants()) do
					if part:IsA("BasePart") and part.CanCollide then
						changed[part] = true
						part.CanCollide = false
					end
				end
			end)
			-- Only restore parts this module changed.
			scope:OnCleanup(function()
				for part in pairs(changed) do
					if part.Parent then
						part.CanCollide = true
					end
				end
			end)
		end,
	},
	{
		Name = "Flight",
		Description = "Camera-relative Flight with smooth constraints, keyboard and mobile controls",
		Category = "Character",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local controller = FlightController.new(env)
			local ok, reason = controller:Start()
			if not ok then error(tostring(reason), 0) end
			local previous = jk.FlightController
			jk.FlightController = controller
			scope:OnCleanup(function()
				controller:Stop()
				if jk.FlightController == controller then jk.FlightController = previous end
			end)
		end,
	},
	{
		Name = "FlightSpeed",
		Description = "Speed used by Flight",
		Category = "Character",
		Type = "Feature",
		DefaultState = true,
		UI = { Control = "Slider", StatePath = "settings.character.flightSpeed", Value = 60, Minimum = 10, Maximum = 300, Step = 5, Width = 132 },
	},

	{
		Name = "FlightResponsiveness", Description = "Acceleration and orientation response used by Flight", Category = "Character", Type = "Feature", DefaultState = true,
		UI = { Control = "Slider", StatePath = "settings.character.flightResponsiveness", Value = 7, Minimum = 2, Maximum = 20, Step = 1, Width = 132 },
	},
	{
		Name = "AntiFling",
		Description = "Detects nearby players with extreme velocity and protects only your local character",
		Category = "Character", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player, players = jk.Services.Players.LocalPlayer, jk.Services.Players
			local run = jk.Services.RunService
			local savedCollisions, lastNotice = {}, 0
			local function restore()
				for part, old in pairs(savedCollisions) do if part and part.Parent then part.CanCollide = old end end
				table.clear(savedCollisions)
			end
			scope:Connect(run.Heartbeat, function()
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart")
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not (root and hum and hum.Health > 0) then restore(); return end
				local suspected, suspectName = false, nil
				for _, other in ipairs(players:GetPlayers()) do
					if other ~= player then
						local otherChar = other.Character
						local otherRoot = otherChar and otherChar:FindFirstChild("HumanoidRootPart")
						if otherRoot and (otherRoot.Position-root.Position).Magnitude < 24 and (otherRoot.AssemblyLinearVelocity.Magnitude > 100 or otherRoot.AssemblyAngularVelocity.Magnitude > 30) then
							suspected, suspectName = true, other.DisplayName or other.Name; break
						end
					end
				end
				if suspected then
					for _, part in ipairs(char:GetDescendants()) do if part:IsA("BasePart") then if savedCollisions[part] == nil then savedCollisions[part] = part.CanCollide end; part.CanCollide = false end end
					root.AssemblyLinearVelocity = Vector3.new(math.clamp(root.AssemblyLinearVelocity.X,-70,70), math.clamp(root.AssemblyLinearVelocity.Y,-70,70), math.clamp(root.AssemblyLinearVelocity.Z,-70,70))
					if os.clock()-lastNotice > 3 then lastNotice=os.clock(); if jk.UI and jk.UI.Notify then pcall(jk.UI.Notify,jk.UI,"Anti-Fling","Suspicious fling velocity near "..tostring(suspectName).."; local collision mitigation applied","Warning",3) end end
				else restore() end
			end)
			scope:OnCleanup(restore)
		end,
	},
	{
		Name = "AntiVoid",
		Description = "Returns your own character to the last grounded safe point before falling below the void threshold",
		Category = "Character",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player, workspaceService = jk.Services.Players.LocalPlayer, jk.Services.Workspace
			local lastSafeCFrame
			local accumulator = 0
			scope:Connect(jk.Services.RunService.Heartbeat, function(dt)
				accumulator += dt
				if accumulator < 0.12 then return end
				accumulator = 0
				local character = player and player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if not (root and humanoid and humanoid.Health > 0) then return end
				local threshold = workspaceService.FallenPartsDestroyHeight
				if root.Position.Y < threshold + 8 then
					if lastSafeCFrame then
						root.CFrame = lastSafeCFrame + Vector3.new(0, 4, 0)
						root.AssemblyLinearVelocity = Vector3.zero
						root.AssemblyAngularVelocity = Vector3.zero
					else
						if jk.UI and jk.UI.Notify then pcall(jk.UI.Notify, jk.UI, "Anti-Void", "No safe position recorded yet", "Warning", 3) end
					end
				elseif humanoid.FloorMaterial ~= Enum.Material.Air and root.Position.Y > threshold + 20 then
					lastSafeCFrame = root.CFrame
				end
			end)
		end,
	},


	{
		Name = "Invisible",
		Description = "Local invisibility: fades your character and hides it from your own camera loop; resumes after respawn and restores everything when disabled",
		Category = "Character", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" },
		Start = function(env)
			local controller = InvisibleController.new(env)
			local ok, reason = controller:Start(env.Scope)
			if not ok then
				error("Invisible activation failed: " .. tostring(reason), 0)
			end
		end
	},
	{
		Name = "TouchFling",
		Description = "Controlled-environment touch-fling physics toggle; restores normal velocity on stop",
		Category = "Movement", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player, run = jk.Services.Players.LocalPlayer, jk.Services.RunService
			local enabled, flip = true, 0.1
			local lastRoot, lastVelocity
			scope:Spawn(function()
				-- Preserve the reference's actual frame order: Heartbeat -> RenderStepped -> Stepped.
				-- A deferred callback can run at an unpredictable point and overwrite the fling pulse too early.
				while enabled do
					run.Heartbeat:Wait()
					if not enabled then break end
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					if root then
						lastRoot = root
						lastVelocity = root.AssemblyLinearVelocity
						root.AssemblyLinearVelocity = lastVelocity * 10000 + Vector3.new(0, 10000, 0)
						run.RenderStepped:Wait()
						if not enabled then break end
						if root.Parent then root.AssemblyLinearVelocity = lastVelocity end
						run.Stepped:Wait()
						if not enabled then break end
						if root.Parent then root.AssemblyLinearVelocity = lastVelocity + Vector3.new(0, flip, 0) end
						flip = -flip
					end
				end
			end)
			scope:OnCleanup(function()
				enabled = false
				if lastRoot and lastRoot.Parent and lastVelocity then
					pcall(function() lastRoot.AssemblyLinearVelocity = lastVelocity end)
				end
			end)
		end,
	},
	{
		Name = "FlingAll",
		Description = "Controlled test: briefly visits each other player's feet while TouchFling-style velocity is active",
		Category = "Movement", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player, players = jk.Services.Players.LocalPlayer, jk.Services.Players
			local run = jk.Services.RunService
			local oldCFrame
			local stop = false
			scope:Spawn(function()
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if not root then if jk.UI and jk.UI.Notify then jk.UI:Notify("Fling All", "Local character root unavailable", "Warning", 3) end; return end
				oldCFrame = root.CFrame
				while not stop do
					local found = false
					for _, target in ipairs(players:GetPlayers()) do
						if stop then break end
						local targetRoot = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
						root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
						if target ~= player and targetRoot and root then
							found = true
							root.CFrame = targetRoot.CFrame * CFrame.new(0, -2.5, 0)
							root.AssemblyLinearVelocity = Vector3.new(0, 1e4, 0)
							run.Heartbeat:Wait()
						end
					end
					if not found then task.wait(0.1) end
				end
			end)
			scope:OnCleanup(function()
				stop = true
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if root and oldCFrame then root.CFrame = oldCFrame; root.AssemblyLinearVelocity = Vector3.zero end
			end)
		end,
	},
	{
		Name = "FlingPlayer",
		Description = "Checklist-driven local fling test; names show DisplayName and @username",
		Category = "Movement", Type = "Feature", DefaultState = true, AlwaysActive = true,
		UI = {
			Control = "Checklist", Name = "Players to fling", StatePath = "settings.character.flingTargets", Columns = 1, SelectAll = false,
			Items = function()
				local players = game:GetService("Players")
				local list = {}
				for _, target in ipairs(players:GetPlayers()) do
					if target ~= players.LocalPlayer then
						list[#list + 1] = { Label = string.format("%s  (@%s)", target.DisplayName, target.Name), Value = target.Name }
					end
				end
				if #list == 0 then list[1] = { Label = "No other players in session", Value = "__none", Disabled = true } end
				return list
			end,
		},
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local player, players, run = jk.Services.Players.LocalPlayer, jk.Services.Players, jk.Services.RunService
			local selected = jk.State:Get("settings.character.flingTargets") or {}
			local savedCFrame
			local function update(value) if type(value) == "table" then selected = value end end
			scope:OnCleanup(jk.State:Subscribe("settings.character.flingTargets", update))
			scope:Spawn(function()
				while true do
					run.Heartbeat:Wait()
					local ownChar = player.Character
					local root = ownChar and ownChar:FindFirstChild("HumanoidRootPart")
					if root then
						local hasSelection = false
						for name, checked in pairs(selected) do
							if checked == true and name ~= "__none" then
								hasSelection = true
								local target = players:FindFirstChild(name)
								local targetChar = target and target.Character
								local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
								local targetHum = targetChar and targetChar:FindFirstChildOfClass("Humanoid")
								if target and targetRoot and targetHum and targetHum.Health > 0 then
									if not savedCFrame then savedCFrame = root.CFrame end
									root.CFrame = targetRoot.CFrame * CFrame.new(0, -2.5, 0)
									root.AssemblyLinearVelocity = Vector3.new(0, 10000, 0)
								end
							end
						end
						if not hasSelection and savedCFrame then
							root.CFrame = savedCFrame
							root.AssemblyLinearVelocity = Vector3.zero
							savedCFrame = nil
						end
					end
				end
			end)
			scope:OnCleanup(function()
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if root then
					if savedCFrame then pcall(function() root.CFrame = savedCFrame end) end
					pcall(function() root.AssemblyLinearVelocity = Vector3.zero end)
				end
			end)
		end,
	},
	{
		Name = "TeleportToPlayer",
		Description = "Teleport next to a player",
		Category = "Movement",
		Type = "Feature",
		Init = bindTeleport,
		UI = { Control = "Dropdown", Placeholder = "Select player", Options = teleportPlayerNames, Width = 130, OnChanged = teleportTo },
	},
	{
		Name = "AdvancedHitboxes",
		Description = "Compact hitbox controls with live scanning, transparency, and visual-only target highlighting",
		Category = "Visual", Type = "Feature", DefaultState = true, AlwaysActive = true,
		UI = {
			Control = "Group", Name = "Hitbox Controls", Gap = 5, Width = 210,
			Controls = {
				{ Caption = "Hitbox expansion", Control = "Toggle", StatePath = "settings.character.hitboxEnabled", Value = false, Width = 95 },
				{ Caption = "Targets", Control = "Segmented", StatePath = "settings.character.hitboxCategory", Value = "AllLiving", Options = { "AllLiving", "Players", "NPCs", "Selected" }, SegmentWidth = 48, Width = 196 },
				{ Caption = "Selected entity", Control = "Dropdown", StatePath = "settings.character.hitboxTarget", Value = "", Options = function()
					local Players = game:GetService("Players")
					local Workspace = game:GetService("Workspace")
					local list = { { Label = "Choose entity…", Value = "" } }
					local counts = {}
					for _, model in ipairs(Workspace:GetDescendants()) do
						if model:IsA("Model") and model:FindFirstChildOfClass("Humanoid") and model:FindFirstChild("HumanoidRootPart") then
							local owner = Players:GetPlayerFromCharacter(model)
							local value = Targets.Identity(model, owner)
							local label = owner and (owner.DisplayName .. "  (@" .. owner.Name .. ")") or model.Name
							list[#list + 1] = { Label = label, Value = value }
							if not owner then counts[model.Name] = (counts[model.Name] or 0) + 1 end
						end
					end
					-- A name shared by several entities gets one entry that targets all of them (same semantics ESP uses).
					for name, count in pairs(counts) do
						if count > 1 then list[#list + 1] = { Label = name .. "  (all " .. count .. ")", Value = "name:" .. name } end
					end
					table.sort(list, function(a,b) return tostring(a.Label) < tostring(b.Label) end)
					return list
				end, Searchable = true, MaxPopupHeight = 180, Width = 196 },
				{ Caption = "Body parts", Control = "Checklist", StatePath = "settings.character.hitboxParts", Columns = 2, SelectAll = true, Width = 196, Items = {
					{ Label = "Head", Value = "Head" }, { Label = "Root", Value = "HumanoidRootPart" },
					{ Label = "Torso", Value = "Torso" }, { Label = "Upper torso", Value = "UpperTorso" },
					{ Label = "Lower torso", Value = "LowerTorso" }, { Label = "Arms", Value = "Arms" }, { Label = "Legs", Value = "Legs" },
				} },
				{ Caption = "Hitbox size", Control = "Slider", StatePath = "settings.character.hitboxSize", Value = 20, Minimum = 2, Maximum = 100, Step = 1, Width = 196 },
				{ Caption = "Hitbox transparency", Control = "Slider", StatePath = "settings.character.hitboxTransparency", Value = 0.15, Minimum = 0, Maximum = 0.8, Step = 0.05, Decimals = 2, Width = 196 },
				{ Caption = "Highlight selected entity", Control = "Toggle", StatePath = "settings.character.hitboxHighlight", Value = false, Width = 110 },
			},
		},
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local ws, players, run = jk.Services.Workspace, jk.Services.Players, jk.Services.RunService
			local original, activeParts = {}, {}
			local scanClock = 0
			local function selectedParts()
				local value = jk.State:Get("settings.character.hitboxParts")
				if type(value) == "table" then return value end
				return { Head=true, HumanoidRootPart=true, Torso=true, UpperTorso=true, LowerTorso=true, Arms=true, Legs=true }
			end
			local function partSelected(part, selection)
				if selection[part.Name] then return true end
				if selection.Arms and (part.Name:find("Arm") or part.Name:find("Hand")) then return true end
				if selection.Legs and (part.Name:find("Leg") or part.Name:find("Foot")) then return true end
				return false
			end
			local function restorePart(part, old)
				if part and part.Parent then pcall(function() part.Size=old.Size; part.Transparency=old.Transparency; part.CanCollide=old.CanCollide end) end
			end
			-- Targeting goes through Core/EntityTargets, the same resolver ESP uses: a selection applies to EVERY living model that
			-- matches it (all duplicates of a name or full name), never just the first one found.
			local highlights, MAX_TARGET_HIGHLIGHTS = {}, 24
			local function selectedSelectors()
				local selector = Targets.Parse(jk.State:Get("settings.character.hitboxTarget"))
				return selector and { selector } or {}
			end
			local function resolveSelected()
				local selectors = selectedSelectors()
				if #selectors == 0 then return {}, {} end
				return Targets.ResolveAll(selectors, ws, {
					Players = players, Mode = "Exact", Limit = 256,
					Filter = function(instance) return instance:IsA("Model") end,
				})
			end
			local function syncHighlights(models)
				local keep, count = {}, 0
				for _, model in ipairs(models) do
					count = count + 1
					if count > MAX_TARGET_HIGHLIGHTS then break end
					keep[model] = true
					if not highlights[model] then
						local item = Instance.new("Highlight")
						item.Name = "JkrouztHitboxTargetHighlight"
						item.FillTransparency = 1
						item.OutlineTransparency = 0
						item.OutlineColor = Color3.fromRGB(90, 170, 255)
						item.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
						item.Parent = ws.CurrentCamera or ws
						item.Adornee = model
						highlights[model] = item
					end
				end
				for model, item in pairs(highlights) do
					if not keep[model] then item:Destroy(); highlights[model] = nil end
				end
			end
			-- Keep the current hitboxes enforced every rendered frame (as in the reference),
			-- while doing the expensive workspace discovery scan at a lower cadence below.
			scope:Connect(run.RenderStepped, function()
				if jk.State:Get("settings.character.hitboxEnabled") ~= true then return end
				local size = math.clamp(tonumber(jk.State:Get("settings.character.hitboxSize")) or 20, 2, 100)
				local transparency = math.clamp(tonumber(jk.State:Get("settings.character.hitboxTransparency")) or 0.15, 0, 0.8)
				for part in pairs(activeParts) do
					if part and part.Parent then
						pcall(function()
							local old = original[part]
							if old then
								part.Size = Vector3.new(math.max(old.Size.X, size), math.max(old.Size.Y, size), math.max(old.Size.Z, size))
								part.Transparency = transparency
								part.CanCollide = false
							end
						end)
					end
				end
			end)
			scope:Connect(run.Heartbeat, function(dt)
				scanClock += dt
				if scanClock < 0.15 then return end
				scanClock = 0
				local hitboxOn = jk.State:Get("settings.character.hitboxEnabled") == true
				local category = jk.State:Get("settings.character.hitboxCategory") or "AllLiving"
				local wantHighlight = jk.State:Get("settings.character.hitboxHighlight") == true
				local chosenList, chosenSet = {}, {}
				if wantHighlight or (hitboxOn and category == "Selected") then chosenList, chosenSet = resolveSelected() end
				syncHighlights(wantHighlight and chosenList or {})
				local desired = {}
				if hitboxOn then
					local selection = selectedParts()
					local size = math.clamp(tonumber(jk.State:Get("settings.character.hitboxSize")) or 20, 2, 100)
					local transparency = math.clamp(tonumber(jk.State:Get("settings.character.hitboxTransparency")) or 0.15, 0, 0.8)
					local function consider(model)
						local hum = model:FindFirstChildOfClass("Humanoid")
						if hum and hum.Health > 0 then
							local owner = players:GetPlayerFromCharacter(model)
							local include = category == "AllLiving" or (category == "Players" and owner ~= nil) or (category == "NPCs" and owner == nil) or (category == "Selected" and chosenSet[model] == true)
							if include then
								for _, part in ipairs(model:GetDescendants()) do
									if part:IsA("BasePart") and partSelected(part, selection) then
										if not original[part] then original[part] = { Size=part.Size, Transparency=part.Transparency, CanCollide=part.CanCollide } end
										local old = original[part]
										part.Size = Vector3.new(math.max(old.Size.X, size), math.max(old.Size.Y, size), math.max(old.Size.Z, size))
										part.Transparency = transparency
										part.CanCollide = false
										desired[part] = true
									end
								end
							end
						end
					end
					if category == "Selected" then
						for _, model in ipairs(chosenList) do consider(model) end -- every match, not a full-workspace walk
					else
						for _, model in ipairs(ws:GetDescendants()) do
							if model:IsA("Model") then consider(model) end
						end
					end
				end
				for part, old in pairs(original) do
					if not desired[part] then restorePart(part, old); original[part] = nil end
				end
				activeParts = desired
			end)
			scope:OnCleanup(function()
				for part, old in pairs(original) do restorePart(part, old) end
				table.clear(original); table.clear(activeParts)
				syncHighlights({})
			end)
		end,
	},

}
