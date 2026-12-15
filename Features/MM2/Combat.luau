-- Features/MM2/Combat: MM2 targeting, dodge, safety, round and chat-command features.
-- Endpoints are the ones already used by Features/MM2/ExpandedFeatures (GetPlayerData, Gun.Shoot, Knife.Events.*);
-- the knife throw remotes (Knife.Events.KnifeThrown and Knife.Throw) follow the YARHM reference.
-- Every world change made here is client-local and is restored when the feature is switched off.
local ctx = ...
local R = { jk = nil }

-- ---------------------------------------------------------------------------------------------------------------------
-- Runtime helpers
local function notify(title, body, level, duration)
    local jk = R.jk
    if jk and jk.UI and type(jk.UI.Notify) == "function" then pcall(jk.UI.Notify, jk.UI, title, body, level or "Info", duration or 3) end
end
local function svc(name) return R.jk and R.jk.Services[name] end
local function LP() local p = svc("Players"); return p and p.LocalPlayer end
local function setting(path, default)
    local jk = R.jk
    if not (jk and jk.State) then return default end
    local ok, value = pcall(function() return jk.State:Get(path) end)
    if ok and value ~= nil then return value end
    return default
end
local function init(env) R.jk = env.Jkrouzt end

local function getRoot(player)
    local char = player and player.Character
    return char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso"))
end
local function getHumanoid(player)
    local char = player and player.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end
local function alive(player)
    local hum = getHumanoid(player)
    return hum ~= nil and hum.Health > 0 and getRoot(player) ~= nil
end
local function zeroVelocity(root)
    if root then
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end
end

-- Roles come from the GetPlayerData RemoteFunction (dead players are omitted), throttled to one call per second.
local rolesCache, rolesAt = nil, 0
local function roles(force)
    if not force and rolesCache and os.clock() - rolesAt < 1 then return rolesCache end
    local rs = svc("ReplicatedStorage")
    local remote = rs and rs:FindFirstChild("GetPlayerData", true)
    if not (remote and remote:IsA("RemoteFunction")) then return rolesCache end
    local ok, data = pcall(function() return remote:InvokeServer() end)
    if not ok or type(data) ~= "table" then return rolesCache end
    local map = {}
    for name, record in pairs(data) do
        if type(name) == "string" and type(record) == "table" and not record.Dead then map[name] = record.Role end
    end
    rolesCache, rolesAt = map, os.clock()
    return map
end
local function roleOf(player)
    local map = roles(false)
    return map and player and map[player.Name] or nil
end
local function playerWithRole(...)
    local wanted = { ... }
    local map = roles(false)
    if not map then return nil end
    for name, role in pairs(map) do
        if table.find(wanted, role) then
            local player = svc("Players"):FindFirstChild(name)
            if player and player ~= LP() and alive(player) then return player end
        end
    end
    return nil
end
local function getKnife(player)
    local char = player and player.Character
    local bp = player and player:FindFirstChildOfClass("Backpack")
    return (char and char:FindFirstChild("Knife")) or (bp and bp:FindFirstChild("Knife"))
end
local function getGun(player)
    local char = player and player.Character
    local bp = player and player:FindFirstChildOfClass("Backpack")
    return (char and char:FindFirstChild("Gun")) or (bp and bp:FindFirstChild("Gun"))
end
local function equip(tool)
    local player = LP()
    local char = player and player.Character
    local hum = getHumanoid(player)
    if tool and char and hum and tool.Parent ~= char then
        pcall(function() hum:EquipTool(tool) end)
        task.wait(0.1)
    end
    return char and tool and char:FindFirstChild(tool.Name) or nil
end
local function isMurderer() return getKnife(LP()) ~= nil end
local function hasGun() return getGun(LP()) ~= nil end

-- ---------------------------------------------------------------------------------------------------------------------
-- Player pickers (dropdown option lists and lookups)
local NONE = "(none)"
local function playerOptions()
    local list = { NONE }
    local players, me = svc("Players"), LP()
    if players then
        for _, p in ipairs(players:GetPlayers()) do if p ~= me then list[#list + 1] = p.Name end end
    end
    return list
end
local function picked(path)
    local name = tostring(setting(path, NONE))
    if name == "" or name == NONE then return nil end
    local p = svc("Players"):FindFirstChild(name)
    if p and p ~= LP() then return p end
    return nil
end
local function findPlayerByText(text)
    text = tostring(text or ""):lower()
    if text == "" then return nil end
    local best
    for _, p in ipairs(svc("Players"):GetPlayers()) do
        if p ~= LP() then
            local name, display = p.Name:lower(), p.DisplayName:lower()
            if name == text or display == text then return p end
            if not best and (name:sub(1, #text) == text or display:sub(1, #text) == text) then best = p end
        end
    end
    return best
end
local function nearestPlayer()
    local root = getRoot(LP())
    if not root then return nil end
    local best, bestDistance
    for _, p in ipairs(svc("Players"):GetPlayers()) do
        if p ~= LP() and alive(p) then
            local distance = (getRoot(p).Position - root.Position).Magnitude
            if not bestDistance or distance < bestDistance then best, bestDistance = p, distance end
        end
    end
    return best
end

-- Briefly moves next to a player, runs `action`, then returns and clears velocity.
local function flick(target, distanceBehind, action)
    local root, tRoot = getRoot(LP()), getRoot(target)
    if not (root and tRoot) then return false, "character root unavailable" end
    local old = root.CFrame
    local position = tRoot.Position - tRoot.CFrame.LookVector * distanceBehind + Vector3.new(0, 1.5, 0)
    root.CFrame = CFrame.lookAt(position, tRoot.Position)
    task.wait(0.08)
    local ok, err = pcall(action)
    local back = getRoot(LP())
    if back then back.CFrame = old; zeroVelocity(back) end
    return ok, err
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Murderer / sheriff actions
local function stabEvents()
    local knife = getKnife(LP())
    local events = knife and knife:FindFirstChild("Events")
    return knife, events and events:FindFirstChild("HandleTouched"), events and events:FindFirstChild("KnifeStabbed")
end

local function stab(target)
    local _, touched, stabbed = stabEvents()
    local tRoot = getRoot(target)
    if not (touched and tRoot) then return false end
    return (pcall(function()
        touched:FireServer(tRoot)
        if stabbed then stabbed:FireServer() end
    end))
end

-- Murderer: kill one player. Tries a direct stab first and flicks next to the target only when that does not land.
local function killPlayer(target)
    if not target or not alive(target) then return false, "target is not alive" end
    local knife = getKnife(LP())
    if not knife then return false, "you are not the murderer (no Knife)" end
    equip(knife)
    for _ = 1, 3 do stab(target); task.wait(0.05) end
    task.wait(0.2)
    if not alive(target) then return true end
    local ok, err = flick(target, 2.5, function()
        for _ = 1, 4 do stab(target); task.wait(0.05) end
    end)
    task.wait(0.15)
    if not ok then return false, tostring(err) end
    return not alive(target)
end

local function gunOrigin(root)
    local attachment = root:FindFirstChild("GunRaycastAttachment")
    return attachment and attachment.WorldCFrame or root.CFrame
end

-- Sheriff / gun holder: shoot one player. `moveBehind` flicks behind the target first (the reliable form).
local function shootPlayer(target, moveBehind)
    if not target or not alive(target) then return false, "target is not alive" end
    local gun = getGun(LP())
    if not gun then return false, "you do not have the Gun" end
    gun = equip(gun) or gun
    local shoot = gun:FindFirstChild("Shoot")
    if not (shoot and shoot:IsA("RemoteEvent")) then return false, "Gun.Shoot unavailable" end
    local function fire()
        local root, tRoot = getRoot(LP()), getRoot(target)
        if not (root and tRoot) then error("character root unavailable") end
        shoot:FireServer(gunOrigin(root), CFrame.new(tRoot.Position))
    end
    if moveBehind then
        local ok, err = flick(target, 10, function() task.wait(0.04); fire() end)
        return ok, ok and nil or tostring(err)
    end
    local ok, err = pcall(fire)
    return ok, ok and nil or tostring(err)
end

local function chat(text)
    local tcs = svc("TextChatService")
    local ok = false
    if tcs then
        ok = pcall(function()
            local channels = tcs:WaitForChild("TextChannels", 2)
            local general = channels and channels:FindFirstChild("RBXGeneral")
            if not general then error("RBXGeneral missing") end
            general:SendAsync(text)
        end)
    end
    if not ok then
        pcall(function()
            local events = svc("ReplicatedStorage"):FindFirstChild("DefaultChatSystemChatEvents")
            events.SayMessageRequest:FireServer(text, "All")
        end)
    end
end

-- Fling: orbits the target's root with large angular velocity until its speed spikes, then returns to the start spot.
local function flingPlayer(target)
    local root, hum = getRoot(LP()), getHumanoid(LP())
    if not (root and hum) then return false, "no character" end
    if not target or not alive(target) then return false, "target is not alive" end
    local origin = root.CFrame
    local started, angle = os.clock(), 0
    while os.clock() - started < 3 and alive(target) do
        local tRoot, mine = getRoot(target), getRoot(LP())
        if not (tRoot and mine) then break end
        if tRoot.AssemblyLinearVelocity.Magnitude > 400 then break end
        angle += 100
        local lift = (math.floor(angle / 100) % 2 == 0) and 1.5 or -1.5
        mine.CFrame = CFrame.new(tRoot.Position + tRoot.AssemblyLinearVelocity * 0.08 + Vector3.new(0, lift, 0)) * CFrame.Angles(math.rad(angle), 0, 0)
        mine.AssemblyLinearVelocity = Vector3.new(9e5, 9e5, 9e5)
        mine.AssemblyAngularVelocity = Vector3.new(9e5, 9e5, 9e5)
        task.wait()
    end
    local settle = os.clock()
    local mine
    repeat
        mine = getRoot(LP())
        if not mine then break end
        mine.CFrame = origin
        zeroVelocity(mine)
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
        task.wait()
    until (mine and (mine.Position - origin.Position).Magnitude < 8) or os.clock() - settle > 1.5
    return true
end

local function findGunDrop()
    for _, inst in ipairs(svc("Workspace"):GetDescendants()) do
        if inst.Name == "GunDrop" and (inst:IsA("BasePart") or inst:IsA("Model")) then
            local part = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart", true)
            if part then return inst, part end
        end
    end
    return nil
end
local function touchPart(root, part)
    if type(firetouchinterest) ~= "function" then return false, "firetouchinterest unavailable in this executor" end
    local ok, err = pcall(function() firetouchinterest(root, part, 0); firetouchinterest(root, part, 1) end)
    return ok, ok and nil or tostring(err)
end
local function grabGunDrop()
    local drop, part = findGunDrop()
    if not drop then return false, "no GunDrop is present" end
    local root = getRoot(LP())
    if not root then return false, "character root unavailable" end
    return touchPart(root, part)
end

-- Throw the knife at a position. Remote shapes: KnifeThrown(handleCFrame, targetCFrame) as in the existing hub notes.
local function throwKnifeAt(position)
    local knife = getKnife(LP())
    if not knife then return false, "you are not the murderer (no Knife)" end
    knife = equip(knife) or knife
    local events = knife:FindFirstChild("Events")
    local thrown = events and events:FindFirstChild("KnifeThrown")
    local root = getRoot(LP())
    local hand = LP().Character and LP().Character:FindFirstChild("RightHand")
    if not (thrown and root) then return false, "KnifeThrown remote unavailable" end
    local ok, err = pcall(function()
        thrown:FireServer(CFrame.new((hand or root).Position), CFrame.new(position))
    end)
    return ok, ok and nil or tostring(err)
end

local function aimPosition(target)
    local tRoot = getRoot(target)
    if not tRoot then return nil end
    return tRoot.Position + tRoot.AssemblyLinearVelocity * 0.12
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Map helpers (spawn points for the safety feature)
local KNOWN_MAPS = {
    Bank2 = true, BioLab = true, Factory = true, Hospital3 = true, Hotel2 = true, House2 = true,
    Mansion2 = true, MilBase = true, Office3 = true, PoliceStation = true, ResearchFacility = true, Workplace = true,
}
local function mapRoot()
    local ws = svc("Workspace")
    local named = ws:FindFirstChild("Map", true)
    if named and (named:IsA("Model") or named:IsA("Folder")) then return named end
    for _, inst in ipairs(ws:GetDescendants()) do
        if KNOWN_MAPS[inst.Name] and (inst:IsA("Model") or inst:IsA("Folder")) then return inst end
    end
    return nil
end
local function mapSpawnPoints()
    local points, map = {}, mapRoot()
    local spawns = map and map:FindFirstChild("Spawns")
    if spawns then
        for _, inst in ipairs(spawns:GetDescendants()) do
            if inst:IsA("BasePart") then points[#points + 1] = inst.CFrame * CFrame.new(0, 3, 0) end
        end
    end
    return points
end
local function lobbyPoint()
    local ws = svc("Workspace")
    for _, child in ipairs(ws:GetChildren()) do
        if (child:IsA("Model") or child:IsA("Folder")) and child.Name:lower():find("lobby", 1, true) then
            local spawns = child:FindFirstChild("Spawns")
            local part = (spawns and spawns:FindFirstChildWhichIsA("BasePart", true)) or child:FindFirstChildWhichIsA("BasePart", true)
            if part then return part.CFrame * CFrame.new(0, 3, 0) end
        end
    end
    return nil
end
local function farthest(points, from, avoidNear, avoidRadius)
    local best, bestDistance
    for _, cf in ipairs(points) do
        local distance = (cf.Position - from).Magnitude
        local tooClose = avoidNear and (cf.Position - avoidNear).Magnitude < avoidRadius
        if not tooClose and (not bestDistance or distance > bestDistance) then best, bestDistance = cf, distance end
    end
    return best
end
local function teleport(cframe)
    local root = getRoot(LP())
    if root and cframe then root.CFrame = cframe; zeroVelocity(root); return true end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Loops: kill innocents, always kill, always shoot
local function killInnocents(env)
    env.Scope:Spawn(function()
        while true do
            if isMurderer() then
                local map = roles(false)
                for _, p in ipairs(svc("Players"):GetPlayers()) do
                    if p ~= LP() and alive(p) and map then
                        local role = map[p.Name]
                        if role ~= "Murderer" and role ~= "Sheriff" and role ~= "Hero" then
                            stab(p); task.wait(0.08)
                        end
                    end
                end
            end
            task.wait(0.35)
        end
    end)
end

local function alwaysKill(env)
    env.Scope:Spawn(function()
        local lastFlick = {}
        while true do
            if isMurderer() then
                for _, path in ipairs({ "settings.mm2.combat.pickA", "settings.mm2.combat.pickB" }) do
                    local target = picked(path)
                    if target and alive(target) then
                        stab(target)
                        local root, tRoot = getRoot(LP()), getRoot(target)
                        if root and tRoot and (root.Position - tRoot.Position).Magnitude > 15 and os.clock() - (lastFlick[target] or 0) > 1.2 then
                            lastFlick[target] = os.clock()
                            flick(target, 2.5, function() for _ = 1, 3 do stab(target); task.wait(0.05) end end)
                        end
                    end
                end
            end
            task.wait(0.3)
        end
    end)
end

local function alwaysShoot(env)
    env.Scope:Spawn(function()
        while true do
            if hasGun() then
                for _, path in ipairs({ "settings.mm2.combat.pickA", "settings.mm2.combat.pickB" }) do
                    local target = picked(path)
                    if target and alive(target) then shootPlayer(target, false); task.wait(0.25) end
                end
            end
            task.wait(0.25)
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Traps
local function isTrap(inst)
    return inst.Name == "Trap" and (inst:IsA("BasePart") or inst:IsA("Model")) and not svc("Players"):GetPlayerFromCharacter(inst)
end
local function antiTrap(env)
    local scope, ws = env.Scope, svc("Workspace")
    local removed = 0
    local function remove(inst)
        if inst.Parent and isTrap(inst) then
            removed += 1
            pcall(function() inst:Destroy() end)
        end
    end
    for _, inst in ipairs(ws:GetDescendants()) do remove(inst) end
    scope:Connect(ws.DescendantAdded, function(inst) task.defer(remove, inst) end)
    notify("Anti Trap", ("Removed %d trap(s); new traps are removed as they appear"):format(removed), "Success")
end

local function trapESP(env)
    local scope, ws = env.Scope, svc("Workspace")
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name = "JkrouztMM2TrapESP"
    folder.Parent = ws
    local marked = {}
    local function mark(inst)
        if marked[inst] or not inst.Parent or not isTrap(inst) then return end
        local adornee = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart", true)
        if not adornee then return end
        local highlight = Instance.new("Highlight")
        highlight.Adornee = inst
        highlight.FillColor, highlight.OutlineColor = Color3.fromRGB(255, 112, 10), Color3.fromRGB(255, 60, 40)
        highlight.FillTransparency, highlight.OutlineTransparency = 0.45, 0
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        highlight.Parent = folder
        local label = Instance.new("BillboardGui")
        label.Adornee, label.Size, label.AlwaysOnTop = adornee, UDim2.fromOffset(60, 18), true
        label.StudsOffset = Vector3.new(0, 2, 0)
        label.Parent = folder
        local text = Instance.new("TextLabel")
        text.Size, text.BackgroundTransparency, text.Text = UDim2.fromScale(1, 1), 1, "TRAP"
        text.TextColor3, text.TextStrokeTransparency, text.Font, text.TextSize = Color3.fromRGB(255, 190, 90), 0.4, Enum.Font.GothamBold, 12
        text.Parent = label
        marked[inst] = { highlight, label }
        inst.AncestryChanged:Connect(function(_, parent)
            if not parent and marked[inst] then
                for _, o in ipairs(marked[inst]) do pcall(function() o:Destroy() end) end
                marked[inst] = nil
            end
        end)
    end
    for _, inst in ipairs(ws:GetDescendants()) do mark(inst) end
    scope:Connect(ws.DescendantAdded, function(inst) task.defer(mark, inst) end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Dodging (thrown knife and bullets): a short sidestep off the projectile's line, only where ground exists underneath.
local dodgeCooldown = 0
local function groundBelow(position)
    local ws, char = svc("Workspace"), LP().Character
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = char and { char } or {}
    return ws:Raycast(position + Vector3.new(0, 3, 0), Vector3.new(0, -16, 0), params) ~= nil
end
-- `origin` and `direction` (unit) describe the projectile line; returns true when a sidestep happened.
local function sidestep(origin, direction, reach, minimumGap)
    local root = getRoot(LP())
    if not root or os.clock() < dodgeCooldown then return false end
    local rel = root.Position - origin
    local along = rel:Dot(direction)
    if along < -2 or along > reach then return false end
    local perp = rel - direction * along
    if perp.Magnitude > minimumGap then return false end
    local side = Vector3.new(perp.X, 0, perp.Z)
    if side.Magnitude < 0.3 then
        local cross = direction:Cross(Vector3.yAxis)
        side = Vector3.new(cross.X, 0, cross.Z)
    end
    if side.Magnitude < 0.1 then return false end
    side = side.Unit
    for _, sign in ipairs({ 1, -1 }) do
        local offset = side * (9 * sign)
        if groundBelow(root.Position + offset) then
            root.CFrame = root.CFrame + offset
            dodgeCooldown = os.clock() + 0.45
            return true
        end
    end
    return false
end

local function dodgeKnife(env)
    local scope, ws = env.Scope, svc("Workspace")
    local runService = svc("RunService")
    local tracked = {}
    local function track(inst)
        if inst.Name == "ThrowingKnife" and inst.Parent then tracked[inst] = { Last = nil, At = nil } end
    end
    for _, inst in ipairs(ws:GetChildren()) do track(inst) end
    scope:Connect(ws.ChildAdded, track)
    scope:Connect(runService.Heartbeat, function()
        if isMurderer() then return end
        for inst, record in pairs(tracked) do
            if not inst.Parent then
                tracked[inst] = nil
            else
                local part = inst:IsA("BasePart") and inst or (inst:IsA("Model") and inst.PrimaryPart) or inst:FindFirstChildWhichIsA("BasePart", true)
                if part then
                    local now = os.clock()
                    local velocity = part.AssemblyLinearVelocity
                    if velocity.Magnitude < 6 and record.Last and now > record.At then
                        velocity = (part.Position - record.Last) / (now - record.At)
                    end
                    record.Last, record.At = part.Position, now
                    if velocity.Magnitude >= 8 then sidestep(part.Position, velocity.Unit, 70, 5.5) end
                end
            end
        end
    end)
end

-- Bullets are announced by ReplicatedStorage.ClientServices.WeaponService.GunFired (RemoteEvent) with
-- (gunHandle, vectorA, vectorB, hitPart). The vector nearer the gun handle is the muzzle. When the shot is aimed at the
-- local character (hit part inside it) or its line passes through it, the character sidesteps off that line at once.
local function dodgeBullet(env)
    local scope = env.Scope
    local rs = svc("ReplicatedStorage")
    scope:Spawn(function()
        local event
        local started = os.clock()
        repeat
            local services = rs:FindFirstChild("ClientServices")
            local weapon = services and services:FindFirstChild("WeaponService")
            event = weapon and weapon:FindFirstChild("GunFired")
            if not event then task.wait(0.5) end
        until event or os.clock() - started > 15
        if not (event and event:IsA("RemoteEvent")) then
            notify("Dodge Bullet", "WeaponService.GunFired was not found", "Warning", 4)
            return
        end
        scope:Connect(event.OnClientEvent, function(handle, a, b, hitPart)
            if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then return end
            local character = LP().Character
            local shooter = typeof(handle) == "Instance" and handle:FindFirstAncestorOfClass("Model") or nil
            if shooter and shooter == character then return end
            local origin, finish = a, b
            if typeof(handle) == "Instance" and handle:IsA("BasePart") and (b - handle.Position).Magnitude < (a - handle.Position).Magnitude then
                origin, finish = b, a
            end
            local line = finish - origin
            if line.Magnitude < 1 then return end
            local targeted = typeof(hitPart) == "Instance" and character ~= nil and hitPart:IsDescendantOf(character)
            dodgeCooldown = 0
            local moved = sidestep(origin, line.Unit, line.Magnitude + (targeted and 40 or 8), targeted and 1e4 or 4.5)
            if moved then task.defer(function() task.wait(0.12); dodgeCooldown = 0 end) end
        end)
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto get safe: murderer within 5 studs -> teleport to the safest known place, keep relocating while followed,
-- return when the murderer leaves, or move to a map spot away from the murderer if it camps at the old place.
local SAFE_TRIGGER, SAFE_RETURN, SAFE_STAY = 5, 35, 8
local function autoGetSafe(env)
    env.Scope:Spawn(function()
        local state, previous, stayFrom = "idle", nil, nil
        local function escapePoint(murdererPos, avoidNear)
            local points = mapSpawnPoints()
            local lobby = lobbyPoint()
            if lobby then points[#points + 1] = lobby end
            return farthest(points, murdererPos, avoidNear, 15)
        end
        while true do
            task.wait(0.1)
            local root = getRoot(LP())
            local murderer = playerWithRole("Murderer")
            local mRoot = getRoot(murderer)
            if not root or not mRoot or isMurderer() or not alive(LP()) then
                state, previous, stayFrom = "idle", nil, nil
            else
                local distance = (mRoot.Position - root.Position).Magnitude
                if state == "idle" then
                    if distance <= SAFE_TRIGGER then
                        previous = root.CFrame
                        if teleport(escapePoint(mRoot.Position, root.Position)) then
                            state, stayFrom = "away", nil
                            notify("Auto Get Safe", "Murderer too close; moved to a safe place", "Warning")
                        end
                    end
                elseif distance <= SAFE_TRIGGER then
                    teleport(escapePoint(mRoot.Position, root.Position)) -- followed: relocate again
                else
                    local fromPrevious = (mRoot.Position - previous.Position).Magnitude
                    if fromPrevious >= SAFE_RETURN then
                        teleport(previous)
                        state, previous, stayFrom = "idle", nil, nil
                        notify("Auto Get Safe", "Murderer left; returned to your previous place", "Info")
                    else
                        stayFrom = stayFrom or os.clock()
                        if os.clock() - stayFrom > SAFE_STAY then
                            local points = mapSpawnPoints()
                            local target = farthest(points, mRoot.Position)
                            if target then
                                teleport(target)
                                notify("Auto Get Safe", "Murderer stayed put; moved to a map spot away from it", "Info")
                            end
                            state, previous, stayFrom = "idle", nil, nil
                        end
                    end
                end
            end
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Knife throw silent aim. Needs metamethod hooking, so it only installs after the explicit consent toggle is on.
local hookState = { Installed = false, Active = false }
local function installThrowHook()
    if hookState.Installed then return true end
    if not (type(hookmetamethod) == "function" and type(getnamecallmethod) == "function") then return false end
    local old
    local function handler(self, ...)
        if hookState.Active and getnamecallmethod() == "FireServer" and typeof(self) == "Instance" then
            local name = self.Name
            if name == "KnifeThrown" or name == "Throw" then
                local target = picked("settings.mm2.combat.single") or nearestPlayer()
                local position = target and alive(target) and aimPosition(target)
                if position then
                    local args = table.pack(...)
                    args[2] = (name == "KnifeThrown") and CFrame.new(position) or position
                    return old(self, table.unpack(args, 1, args.n))
                end
            end
        end
        return old(self, ...)
    end
    if type(newcclosure) == "function" then handler = newcclosure(handler) end
    local ok, previous = pcall(hookmetamethod, game, "__namecall", handler)
    if not ok then return false end
    old = previous
    hookState.Installed = true
    return true
end
local function knifeSilentAim(env)
    if setting("settings.mm2.combat.hookConsent", false) ~= true then
        notify("Knife Silent Aim", "Turn on the hooking-risk consent in Combat Targets first", "Warning", 4)
        return
    end
    if not installThrowHook() then
        notify("Knife Silent Aim", "hookmetamethod / getnamecallmethod is unavailable in this executor", "Warning", 4)
        return
    end
    hookState.Active = true
    env.Scope:OnCleanup(function() hookState.Active = false end)
    notify("Knife Silent Aim", "Your knife throws now fly to the picked target (or the nearest player)", "Success")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Chat admin commands (only your own messages): <prefix>kill sheriff|murderer|<player>, fling murderer|sheriff,
-- give gun, reveal murderer|sheriff
local function adminCommands(env)
    local scope, jk = env.Scope, env.Jkrouzt
    local me = LP()
    local lastKey, lastAt = nil, 0

    local function name(player) return player and player.Name or "-" end
    local function sheriffPlayer() return playerWithRole("Sheriff", "Hero") end
    local function run(label, fn, ...)
        local ok, success, reason = pcall(fn, ...)
        if not ok then notify("Command", label .. ": " .. tostring(success), "Warning")
        elseif success == false then notify("Command", label .. ": " .. tostring(reason or "failed"), "Warning")
        else notify("Command", label .. " done", "Success") end
    end

    local function handle(message)
        local prefix = tostring(setting("settings.mm2.admin.prefix", "!"))
        if prefix == "" then prefix = "!" end
        if message:sub(1, #prefix) ~= prefix then return end
        local words = {}
        for word in message:sub(#prefix + 1):gmatch("%S+") do words[#words + 1] = word end
        local command = (words[1] or ""):lower()
        local argument = table.concat(words, " ", 2)
        local lowered = argument:lower()
        if command == "kill" then
            if lowered == "murderer" then
                local target = playerWithRole("Murderer")
                if not target then return notify("Command", "kill murderer: no living murderer", "Warning") end
                run("kill murderer", shootPlayer, target, true)
            elseif lowered == "sheriff" then
                local target = sheriffPlayer()
                if not target then return notify("Command", "kill sheriff: no living sheriff", "Warning") end
                run("kill sheriff", killPlayer, target)
            else
                local target = findPlayerByText(argument)
                if not target then return notify("Command", "kill: player not found", "Warning") end
                run("kill " .. target.Name, killPlayer, target)
            end
        elseif command == "fling" then
            local target = (lowered == "murderer" and playerWithRole("Murderer")) or (lowered == "sheriff" and sheriffPlayer()) or nil
            if not target then return notify("Command", "fling: use murderer or sheriff (must be alive)", "Warning") end
            run("fling " .. target.Name, flingPlayer, target)
        elseif command == "give" and lowered == "gun" then
            run("give gun", grabGunDrop)
        elseif command == "reveal" then
            if lowered == "murderer" then chat("Murderer: " .. name(playerWithRole("Murderer") or (isMurderer() and me or nil)))
            elseif lowered == "sheriff" then chat("Sheriff: " .. name(sheriffPlayer() or (hasGun() and me or nil)))
            else notify("Command", "reveal: use murderer or sheriff", "Warning") end
        end
    end
    -- Player.Chatted and TextChatService can both report the same message; one is handled per half second.
    local function once(message)
        local now = os.clock()
        if message == lastKey and now - lastAt < 0.5 then return end
        lastKey, lastAt = message, now
        task.spawn(handle, message)
    end
    scope:Connect(me.Chatted, once)
    local tcs = svc("TextChatService")
    if tcs then
        pcall(function()
            scope:Connect(tcs.MessageReceived, function(msg)
                if msg.TextSource and msg.TextSource.UserId == me.UserId then once(msg.Text) end
            end)
        end)
    end
    notify("Admin Commands", "Listening for " .. tostring(setting("settings.mm2.admin.prefix", "!")) .. "kill / fling / give gun / reveal", "Success")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto grab gun / auto kill murderer / auto kill sheriff
local function autoGrabGun(env)
    env.Scope:Spawn(function()
        local lastFlick = 0
        while true do
            if not isMurderer() and not hasGun() then
                local drop, part = findGunDrop()
                local root = getRoot(LP())
                if drop and root then
                    touchPart(root, part)
                    task.wait(0.4)
                    -- Touching from range did not work: hop to the drop, touch it, and hop back.
                    if not hasGun() and drop.Parent and os.clock() - lastFlick > 2 then
                        lastFlick = os.clock()
                        local back = getRoot(LP())
                        if back then
                            local origin = back.CFrame
                            back.CFrame = part.CFrame + Vector3.new(0, 2, 0)
                            task.wait(0.15)
                            local there = getRoot(LP())
                            if there then touchPart(there, part) end
                            task.wait(0.25)
                            local returned = getRoot(LP())
                            if returned then returned.CFrame = origin; zeroVelocity(returned) end
                        end
                    end
                end
            end
            task.wait(0.3)
        end
    end)
end

local function autoKillMurderer(env)
    env.Scope:Spawn(function()
        local attempts = 0
        while true do
            local murderer = hasGun() and not isMurderer() and playerWithRole("Murderer") or nil
            if murderer then
                attempts += 1
                shootPlayer(murderer, attempts % 3 == 0) -- every third attempt hops behind the target
                task.wait(1)
            else
                attempts = 0
                task.wait(0.25)
            end
        end
    end)
end

local function autoKillSheriff(env)
    env.Scope:Spawn(function()
        while true do
            local sheriff = isMurderer() and playerWithRole("Sheriff", "Hero") or nil
            if sheriff then
                killPlayer(sheriff)
                task.wait(0.6)
            else
                task.wait(0.25)
            end
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Instant self-role notification: the Knife / Gun appearing locally is caught within 0.15 s; Innocent and Hero come
-- from GetPlayerData, polled every 0.6 s.
local function notifySelfRole(env)
    env.Scope:Spawn(function()
        local last, lastPoll, serverRole = nil, 0, nil
        while true do
            if os.clock() - lastPoll > 0.6 then
                lastPoll = os.clock()
                local map = roles(true)
                serverRole = map and map[LP().Name] or nil
            end
            local role
            if getKnife(LP()) then role = "Murderer"
            elseif getGun(LP()) then role = (serverRole == "Hero") and "Hero" or "Sheriff"
            else role = serverRole end
            if role and role ~= last then
                last = role
                notify("Your role", "You are the " .. role, role == "Murderer" and "Warning" or "Info", 5)
            elseif not role then
                last = nil -- no role any more: the round is over
            end
            task.wait(0.15)
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Round timer: reads workspace.RoundTimerPart's SurfaceGui directly and shows whatever it actually contains — the
-- overlay never guesses or reformats a number; it only mirrors real content once the SurfaceGui is confirmed present.
local function roundTimerSurface()
    local part = svc("Workspace"):FindFirstChild("RoundTimerPart")
    return part and part:FindFirstChildWhichIsA("SurfaceGui", true)
end
-- Every non-empty TextLabel/TextButton under the SurfaceGui, in descendant order, joined as one line.
local function readRoundTimerContent()
    local gui = roundTimerSurface()
    if not gui then return nil end
    local pieces = {}
    for _, d in ipairs(gui:GetDescendants()) do
        if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Text and d.Text ~= "" then pieces[#pieces + 1] = d.Text end
    end
    if #pieces == 0 then return nil end
    return table.concat(pieces, " ")
end
local function timerSeconds(text)
    if not text then return nil end
    local m, s = text:match("(%d+):(%d+)")
    if m then return tonumber(m) * 60 + tonumber(s) end
    local only = text:match("(%d+)")
    return only and tonumber(only) or nil
end
local function roundTimer(env)
    local scope = env.Scope
    local parent = (type(gethui) == "function" and gethui()) or LP():FindFirstChildOfClass("PlayerGui")
    local gui = scope:Instance(Instance.new("ScreenGui"))
    gui.Name, gui.ResetOnSpawn, gui.DisplayOrder = "JkrouztMM2RoundTimer", false, 50
    gui.Parent = parent
    local label = Instance.new("TextLabel")
    label.AnchorPoint, label.Position, label.Size = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 44), UDim2.fromOffset(160, 28)
    label.BackgroundColor3, label.BackgroundTransparency = Color3.fromRGB(16, 18, 24), 0.25
    label.TextColor3, label.Font, label.TextSize = Color3.fromRGB(235, 238, 245), Enum.Font.GothamBold, 14
    label.Text, label.TextScaled = "Waiting for timer...", true
    label.Parent = gui
    local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 8); corner.Parent = label
    local lastSeconds, alerted30, alerted10 = nil, false, false
    scope:Spawn(function()
        while true do
            -- Checked first: no SurfaceGui yet means nothing to display, and no alerts should fire from stale data.
            if not roundTimerSurface() then
                label.Text = "Waiting for timer..."
                label.TextColor3 = Color3.fromRGB(235, 238, 245)
                lastSeconds, alerted30, alerted10 = nil, false, false
            else
                local content = readRoundTimerContent()
                if content then
                    label.Text = content
                    if R.jk and R.jk.State then pcall(function() R.jk.State:Set("runtime.mm2.roundTimer", content) end) end
                    local seconds = timerSeconds(content)
                    if seconds then
                        label.TextColor3 = (seconds <= 10 and Color3.fromRGB(255, 95, 95)) or (seconds <= 30 and Color3.fromRGB(255, 190, 90)) or Color3.fromRGB(235, 238, 245)
                        if lastSeconds and seconds > lastSeconds + 5 then alerted30, alerted10 = false, false end -- a new round started
                        if seconds <= 30 and seconds > 10 and not alerted30 then alerted30 = true; notify("Round Timer", "30 seconds left", "Info", 3) end
                        if seconds <= 10 and seconds > 0 and not alerted10 then alerted10 = true; notify("Round Timer", "10 seconds left", "Warning", 3) end
                        lastSeconds = seconds
                    end
                else
                    label.Text = "Waiting for timer..."
                end
            end
            task.wait(0.2)
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Toys: ReplicatedStorage.Remotes.Extras.ReplicateToy:InvokeServer(toyKey). Keys come from the live
-- ReplicatedStorage.Database.Sync.Toys module when it can be required, else from the supplied Toys source.
local TOY_FALLBACK = {
    { "Fireflies", "Firefly Jar" },
    { "ChocolateMilk", "Chocolate Milk" },
    { "SprayPaint", "Spray Paint" },
    { "FakeBomb", "Prank Bomb" },
    { "IceCream", "Ice Cream" },
    { "Pizza", "Pizza" },
    { "Teddy", "Teddy Bear" },
    { "PumpkinBucket", "Treat Bucket" },
    { "ZombieFriend", "Zombie Friend" },
    { "CandyToy", "Toy Candy" },
    { "SnowTokenToy", "Toy Token" },
    { "CandyToy2020", "Toy Candy 2" },
    { "ScaryKey", "Key Toy" },
    { "GGSign", "GG Sign" },
    { "BooSign", "BooSign" },
    { "ReaverSign", "Reaver Sign" },
    { "SnowballToy2020", "Snowball" },
    { "CandyToy2021", "Candy" },
    { "TeamSurvivors", "Survivor Sign" },
    { "TeamZombies", "Zombie Sign" },
    { "CandyToy2022", "Candy Emote" },
    { "EggToy2023", "Egg Toy" },
    { "BeachBall2023", "Beach Ball" },
    { "Pumpkin2023", "Pumpkin Toy" },
    { "Pie2023", "Pie" },
    { "Cookie2023", "Cookie" },
    { "Bunny2024", "Bunny Toy" },
    { "CommonEgg2024", "Egg Toy '24" },
    { "RareEgg2024", "Rare Egg Toy '24" },
    { "CommonEgg2025", "Egg Toy '25" },
    { "RareEgg2025", "Rare Egg Toy '25" },
    { "Coconut2024", "Coconut" },
    { "SandBucket2024", "Sand Bucket" },
    { "WaterBalloon2024", "Water Balloon" },
    { "Gravestone2024", "Gravestone" },
    { "MagicBook2024", "Spellbook" },
    { "Candle2024", "Candle" },
    { "Lantern2024", "Villager's Lantern" },
    { "Santa2024", "Santa" },
    { "TreeToy2024", "Tree" },
    { "Snowman2024", "Snowman" },
    { "Snowglobe2024", "Snowglobe" },
    { "VolleyBall2025", "Volleyball" },
    { "IceCream2025", "Ice Cream" },
    { "Flamingo2025", "Flamingo" },
    { "AlienPlushie", "Alien Plush" },
    { "CandyBucket2025", "Candy Bucket" },
    { "Pumpkin2025", "Pumpkin" },
    { "Coffee2025", "Latte" },
    { "Santa2025", "Santa Plushie" },
    { "Candle2025", "Candle" },
    { "Bell2025", "Bell" },
    { "VelvetCake2025", "Velvet Cake" },
    { "Heart2026", "Heart" },
    { "RCCar26", "RC Car" },
    { "Bubbles26", "Bubble Blower" },
    { "Broom26", "Broom" },
    { "WitchsBrew26", "Witches Brew" },
    { "ZombiePlush26", "Zombie Plush" },
    { "Skull26", "Skull" },
    { "Pumpkin26", "Pumpkin" },
    { "Cauldron26", "Cauldron" },
}
local function toyEntries()
    local entries = {}
    local rs = svc("ReplicatedStorage")
    local database = rs:FindFirstChild("Database")
    local sync = database and database:FindFirstChild("Sync")
    local module = sync and sync:FindFirstChild("Toys")
    if module and module:IsA("ModuleScript") then
        local ok, data = pcall(require, module)
        if ok and type(data) == "table" then
            for key, record in pairs(data) do
                if type(key) == "string" and type(record) == "table" then entries[#entries + 1] = { key, tostring(record.Name or key) } end
            end
        end
    end
    if #entries == 0 then
        for _, pair in ipairs(TOY_FALLBACK) do entries[#entries + 1] = { pair[1], pair[2] } end
    end
    table.sort(entries, function(x, y) return x[2]:lower() < y[2]:lower() or (x[2]:lower() == y[2]:lower() and x[1] < y[1]) end)
    return entries
end
local function toyOptions()
    local list = {}
    for _, entry in ipairs(toyEntries()) do list[#list + 1] = ("%s (%s)"):format(entry[2], entry[1]) end
    return list
end
local function requestToy(key)
    local rs = svc("ReplicatedStorage")
    local remotes = rs:FindFirstChild("Remotes")
    local extras = remotes and remotes:FindFirstChild("Extras")
    local remote = extras and extras:FindFirstChild("ReplicateToy")
    if not (remote and remote:IsA("RemoteFunction")) then return false, "Remotes.Extras.ReplicateToy was not found" end
    local ok, result = pcall(function() return remote:InvokeServer(key) end)
    if not ok then return false, tostring(result) end
    -- The server replies nil (or false) when the toy could not be given — that is a failure, not a quiet success.
    if result == nil then return false, "server returned nil — toy unavailable or the request failed" end
    if result == false then return false, "server rejected the request" end
    return true, result
end
local function selectedToyKey()
    local selected = tostring(setting("settings.mm2.toys.selected", ""))
    return selected:match("%(([%w_]+)%)$")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- UI
local function button(caption, label, fn, width)
    return {
        Caption = caption, Control = "Button", Label = label, Width = width or 150,
        OnClick = function()
            local ok, success, reason = pcall(fn)
            if not ok then notify(caption, tostring(success), "Warning")
            elseif success == false then notify(caption, tostring(reason or "failed"), "Warning") end
        end,
    }
end

local targetControls = {
    { Caption = "Single target", Control = "Dropdown", StatePath = "settings.mm2.combat.single", Value = NONE, Options = playerOptions, EmptyText = "(no other players)", Width = 180 },
    button("Sheriff shoot", "SHOOT SINGLE TARGET", function()
        local target = picked("settings.mm2.combat.single")
        if not target then return false, "pick a single target first" end
        local ok, reason = shootPlayer(target, true)
        if ok then notify("Sheriff shoot", "Shot sent at " .. target.Name, "Success") end
        return ok, reason
    end, 180),
    button("Murderer kill", "KILL SINGLE TARGET", function()
        local target = picked("settings.mm2.combat.single")
        if not target then return false, "pick a single target first" end
        local ok, reason = killPlayer(target)
        if ok then notify("Murderer kill", target.Name .. " eliminated", "Success") end
        return ok, reason
    end, 170),
    button("Knife throw", "THROW KNIFE AT TARGET", function()
        local target = picked("settings.mm2.combat.single") or nearestPlayer()
        if not target then return false, "no target available" end
        local position = aimPosition(target)
        if not position then return false, "target has no character" end
        return throwKnifeAt(position)
    end, 185),
    { Caption = "Always target A", Control = "Dropdown", StatePath = "settings.mm2.combat.pickA", Value = NONE, Options = playerOptions, EmptyText = "(no other players)", Width = 180 },
    { Caption = "Always target B", Control = "Dropdown", StatePath = "settings.mm2.combat.pickB", Value = NONE, Options = playerOptions, EmptyText = "(no other players)", Width = 180 },
    { Caption = "Allow metamethod hooking for Knife Silent Aim (risk)", Control = "Toggle", StatePath = "settings.mm2.combat.hookConsent", Value = false },
    { Caption = "Chat command prefix", Control = "TextInput", StatePath = "settings.mm2.admin.prefix", Value = "!", Width = 70 },
}

local toyControls = {
    { Caption = "Toy", Control = "Dropdown", StatePath = "settings.mm2.toys.selected", Value = "", Options = toyOptions, Searchable = true, Width = 190 },
    button("Get toy", "GET SELECTED TOY", function()
        local key = selectedToyKey()
        if not key then return false, "pick a toy first" end
        local ok, result = requestToy(key)
        if ok then notify("Toys", ("Requested %s (server replied: %s)"):format(key, tostring(result)), "Success") end
        return ok, result
    end, 170),
    button("Get all", "GET ALL TOYS", function()
        local sent = 0
        for _, entry in ipairs(toyEntries()) do
            if requestToy(entry[1]) then sent += 1 end
            task.wait(0.35)
        end
        notify("Toys", ("Requested %d toy(s)"):format(sent), "Success")
    end, 140),
}

local function toggleFeature(name, description, start)
    return { Name = name, Description = description, Category = "MM2", Type = "Feature", DefaultState = false, UI = { Control = "Toggle" }, Init = init, Start = start }
end

return {
    {
        Name = "MM2CombatTargets",
        Description = "Pick a single target for sheriff shots, murderer kills and knife throws; pick two always-targets; set the chat command prefix",
        Category = "MM2", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Combat Targets", Collapsible = true, Collapsed = false, Gap = 5, Width = 245, Controls = targetControls },
        Init = init,
    },
    toggleFeature("MM2KillInnocents", "Murderer only: repeatedly stabs innocents and leaves the sheriff and hero alone", killInnocents),
    toggleFeature("MM2AlwaysKill", "Murderer only: keeps stabbing the always-targets A and B until they are dead", alwaysKill),
    toggleFeature("MM2AlwaysShoot", "Gun holder: keeps shooting the always-targets A and B", alwaysShoot),
    toggleFeature("MM2AntiTrap", "Removes every Trap object from your client, including new ones as they appear", antiTrap),
    toggleFeature("MM2TrapESP", "Highlights and labels every Trap object", trapESP),
    toggleFeature("MM2DodgeKnife", "Sidesteps thrown knives that are heading along a line through you", dodgeKnife),
    toggleFeature("MM2DodgeBullet", "Sidesteps shots announced by WeaponService.GunFired when they are aimed at you or pass through you", dodgeBullet),
    toggleFeature("MM2AutoGetSafe", "Teleports away when the murderer gets within 5 studs, keeps relocating while followed, and returns when it leaves", autoGetSafe),
    toggleFeature("MM2AutoGrabGun", "Picks up a dropped gun automatically, hopping to it and back when a range touch is not enough", autoGrabGun),
    toggleFeature("MM2AutoKillMurderer", "Gun holder: keeps shooting the murderer until it is dead", autoKillMurderer),
    toggleFeature("MM2AutoKillSheriff", "Murderer only: keeps stabbing the sheriff or hero until dead", autoKillSheriff),
    toggleFeature("MM2NotifyRole", "Notifies your role the moment you receive the Knife, Gun or an Innocent role", notifySelfRole),
    toggleFeature("MM2RoundTimer", "Shows the round timer from RoundTimerPart on screen and alerts at 30 and 10 seconds", roundTimer),
    {
        Name = "MM2Toys", Description = "Request any toy through the ReplicateToy remote, one at a time or all at once",
        Category = "MM2", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Toys", Collapsible = true, Collapsed = true, Gap = 5, Width = 245, Controls = toyControls },
        Init = init,
    },
    toggleFeature("MM2KnifeSilentAim", "Redirects your own knife throws to the picked target or nearest player (needs hooking consent)", knifeSilentAim),
    toggleFeature("MM2AdminCommands", "Chat commands from your own messages: kill, fling, give gun, reveal", adminCommands),
}
