-- Jkrouzt MM2 expanded feature set.
-- The expanded MM2 feature set is namespaced to avoid collisions with existing modules.
-- Feature behavior is integrated into the Jkrouzt MM2 pack.

-- Features/MM2/FeatureSuite: the ten requested MM2 features, adapted from the supplied
-- feature scripts only. Jkrouzt owns UI, lifecycle, state, and presentation.
-- Reference-derived endpoints used here:
--   ReplicatedStorage:GetPlayerData (RemoteFunction):InvokeServer()
--   Gun.Shoot:FireServer(origin, targetCFrame)
--   Gun.KnifeLocal.CreateBeam.RemoteFunction:InvokeServer(1, targetPosition, "AH2")
--   Knife.Events.HandleTouched:FireServer(targetRoot)
--   Knife.Events.KnifeStabbed:FireServer()
--   Knife.Events.KnifeThrown:FireServer(handleCFrame, targetCFrame)
--   firetouchinterest(root, target, 0/1) for the reference's touch-based pickup/collection.
-- No endpoint names or argument shapes are invented here.

local ctx = ...
local grabRuntime, teleportRuntime, shootRuntime
local function notify(jk, title, body, level, duration)
    if jk and jk.UI and type(jk.UI.Notify) == "function" then
        pcall(jk.UI.Notify, jk.UI, title, body, level or "Info", duration or 4)
    end
end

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
local function getPosition(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model") then
        local ok, cf = pcall(inst.GetPivot, inst)
        if ok then return cf.Position end
    end
    return nil
end
local function getRoles(jk)
    local rs = jk.Services.ReplicatedStorage
    local remote = rs and rs:FindFirstChild("GetPlayerData", true)
    if not remote or not remote:IsA("RemoteFunction") then
        return nil, "GetPlayerData RemoteFunction not found"
    end
    local ok, data = pcall(function() return remote:InvokeServer() end)
    if not ok or type(data) ~= "table" then
        return nil, "GetPlayerData invocation failed: " .. tostring(data)
    end
    local roles = {}
    for playerName, record in pairs(data) do
        if type(playerName) == "string" and type(record) == "table" and not record.Dead then
            roles[playerName] = record.Role
        end
    end
    return roles
end
local function findRolePlayer(jk, role)
    local roles = getRoles(jk)
    if not roles then return nil end
    for name, currentRole in pairs(roles) do
        if currentRole == role then
            local player = jk.Services.Players:FindFirstChild(name)
            if player and player ~= jk.Services.Players.LocalPlayer and alive(player) then
                return player
            end
        end
    end
    return nil
end
local function getMapRoot(ws)
    local named = ws:FindFirstChild("Map", true)
    if named and (named:IsA("Model") or named:IsA("Folder")) then return named end
    local known = {
        Bank2=true, BioLab=true, Factory=true, Hospital3=true, Hotel2=true,
        House2=true, Mansion2=true, MilBase=true, Office3=true,
        PoliceStation=true, ResearchFacility=true, Workplace=true,
    }
    for _, inst in ipairs(ws:GetDescendants()) do
        if known[inst.Name] and (inst:IsA("Model") or inst:IsA("Folder")) then return inst end
    end
    return nil
end
local function findGun(ws)
    for _, inst in ipairs(ws:GetDescendants()) do
        if inst.Name == "GunDrop" and (inst:IsA("BasePart") or inst:IsA("Model")) then
            return inst
        end
    end
    return nil
end
local function isCoin(inst)
    if not inst:IsA("BasePart") or inst.Name ~= "Coin_Server" then return false end
    if inst:GetAttribute("Collected") == true then return false end
    for _, child in ipairs(inst:GetChildren()) do
        if child.Name == "TouchInterest" or child.ClassName == "TouchTransmitter" then return true end
    end
    return false
end
local function findCoins(container)
    local coins = {}
    for _, inst in ipairs(container:GetDescendants()) do
        if isCoin(inst) then coins[#coins+1] = inst end
    end
    return coins
end
local function getKnife(player)
    local char = player and player.Character
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    return (char and char:FindFirstChild("Knife")) or (backpack and backpack:FindFirstChild("Knife"))
end
local function getGunTool(player)
    local char = player and player.Character
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    return (char and char:FindFirstChild("Gun")) or (backpack and backpack:FindFirstChild("Gun"))
end
local function touchPickup(root, target)
    if not root or not target then return false, "character root or target missing" end
    if type(firetouchinterest) ~= "function" then
        return false, "executor firetouchinterest capability unavailable"
    end
    local ok, err = pcall(function()
        firetouchinterest(root, target, 0)
        firetouchinterest(root, target, 1)
    end)
    return ok, err
end
local function getGunRemote(tool)
    return tool and tool:FindFirstChild("Shoot")
end
local function getGunOrigin(root)
    local attachment = root and root:FindFirstChild("GunRaycastAttachment")
    return attachment and attachment.WorldCFrame or (root and root.CFrame)
end
local function getKnifeEvents(knife)
    return knife and knife:FindFirstChild("Events")
end

-- 1. ROLE / PLAYER ESP
local function roleESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local players, ws = jk.Services.Players, jk.Services.Workspace
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name = "JkrouztMM2RoleESP"
    folder.Parent = ws
    local records, roles = {}, {}
    local colors = {
        Murderer=Color3.fromRGB(245,70,75), Sheriff=Color3.fromRGB(75,145,255),
        Hero=Color3.fromRGB(255,205,65), Innocent=Color3.fromRGB(95,220,145),
    }
    local function clear(player)
        local rec = records[player]
        if rec then
            if rec.highlight then rec.highlight:Destroy() end
            if rec.billboard then rec.billboard:Destroy() end
            records[player] = nil
        end
    end
    local function update(player)
        if player == players.LocalPlayer then clear(player); return end
        local role, char = roles[player.Name], player.Character
        local head = char and char:FindFirstChild("Head")
        if not role or not char or not head then clear(player); return end
        local rec = records[player]
        if rec and rec.character ~= char then clear(player); rec = nil end
        if not rec then
            rec = {character=char}
            records[player] = rec
            local hi = Instance.new("Highlight")
            hi.Name, hi.Adornee = "JkrouztRoleHighlight", char
            hi.DepthMode, hi.FillTransparency = Enum.HighlightDepthMode.AlwaysOnTop, 0.78
            hi.Parent = folder
            rec.highlight = hi
            local gui = Instance.new("BillboardGui")
            gui.Name, gui.Adornee, gui.Size = "JkrouztRoleLabel", head, UDim2.fromOffset(180,28)
            gui.StudsOffset, gui.AlwaysOnTop, gui.Parent = Vector3.new(0,2.6,0), true, folder
            local label = Instance.new("TextLabel")
            label.BackgroundTransparency, label.Size = 1, UDim2.fromScale(1,1)
            label.Font, label.TextSize, label.TextStrokeTransparency = Enum.Font.GothamBold, 13, 0.25
            label.Parent = gui
            rec.billboard, rec.label = gui, label
        end
        local color = colors[role] or colors.Innocent
        rec.highlight.FillColor, rec.highlight.OutlineColor = color, color
        rec.label.Text, rec.label.TextColor3 = string.upper(tostring(role)) .. " · " .. player.DisplayName, color
    end
    local function refresh()
        local data, err = getRoles(jk)
        if data then roles = data else env.Log:Warn("Role data unavailable: %s", tostring(err)) end
        for _, p in ipairs(players:GetPlayers()) do update(p) end
    end
    for _, p in ipairs(players:GetPlayers()) do
        scope:Connect(p.CharacterAdded, function() task.defer(function() update(p) end) end)
        scope:Connect(p.CharacterRemoving, function() clear(p) end)
    end
    scope:Connect(players.PlayerAdded, function(p)
        scope:Connect(p.CharacterAdded, function() task.defer(function() update(p) end) end)
        scope:Connect(p.CharacterRemoving, function() clear(p) end)
    end)
    scope:Connect(players.PlayerRemoving, clear)
    scope:Spawn(function() while true do refresh(); task.wait(2.5) end end)
    scope:OnCleanup(function() for p in pairs(records) do clear(p) end; table.clear(roles) end)
    refresh()
end

-- 2. GUN ESP
local function gunESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local ws = jk.Services.Workspace
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name, folder.Parent = "JkrouztMM2GunESP", ws
    local tracked = {}
    local function remove(inst)
        local marker = tracked[inst]
        if marker then tracked[inst]=nil; (marker.holder or marker):Destroy() end
    end
    local function add(inst)
        if tracked[inst] or inst.Name ~= "GunDrop" then return end
        if not (inst:IsA("BasePart") or inst:IsA("Model")) then return end
        local target = inst:IsA("BasePart") and inst or inst:FindFirstChildWhichIsA("BasePart", true)
        if not target then return end
        local hi = Instance.new("Highlight")
        hi.Name, hi.Adornee = "JkrouztGunHighlight", inst
        hi.FillColor, hi.OutlineColor, hi.FillTransparency = Color3.fromRGB(255,0,0), Color3.fromRGB(255,0,0), 0.45
        hi.DepthMode, hi.Parent = Enum.HighlightDepthMode.AlwaysOnTop, folder
        local holder = Instance.new("Folder"); holder.Name="GunMarkers"; holder.Parent=folder
        hi.Parent = holder
        local gui = Instance.new("BillboardGui")
        gui.Name, gui.Adornee, gui.Size = "JkrouztGunLabel", target, UDim2.fromOffset(135,28)
        gui.StudsOffset, gui.AlwaysOnTop, gui.Parent = Vector3.new(0,2.3,0), true, holder
        local label = Instance.new("TextLabel")
        label.Name, label.BackgroundTransparency, label.Size = "Label", 1, UDim2.fromScale(1,1)
        label.Font, label.TextSize, label.TextStrokeTransparency = Enum.Font.GothamBold, 14, 0.15
        label.Text, label.TextColor3, label.Parent = "GUN DROP", Color3.fromRGB(255,0,0), gui
        tracked[inst] = {holder=holder, highlight=hi, label=label}
        notify(jk, "Gun Drop", "The dropped gun has appeared", "Success", 4)
    end
    for _, inst in ipairs(ws:GetDescendants()) do add(inst) end
    scope:Connect(ws.DescendantAdded, add)
    scope:Connect(ws.DescendantRemoving, remove)
    local hue = 0
    scope:Spawn(function()
        while true do
            hue = (hue + 0.012) % 1
            local color = Color3.fromHSV(hue, 1, 1)
            for _, marker in pairs(tracked) do
                if marker.highlight and marker.highlight.Parent then marker.highlight.FillColor, marker.highlight.OutlineColor = color, color end
                if marker.label and marker.label.Parent then marker.label.TextColor3 = color end
            end
            task.wait(0.03)
        end
    end)
    scope:OnCleanup(function() for inst in pairs(tracked) do remove(inst) end end)
end

-- 3. GUN GRAB
local function grabGun(env)
    local jk = env.Jkrouzt
    local ws, player = jk.Services.Workspace, jk.Services.Players.LocalPlayer
    local root = getRoot(player)
    local gun = findGun(ws)
    if not gun then notify(jk,"Gun Grab","No GunDrop is currently present","Warning"); return end
    local target = gun:IsA("BasePart") and gun or gun:FindFirstChildWhichIsA("BasePart",true)
    local ok, err = touchPickup(root,target)
    if ok then notify(jk,"Gun Grab","Reference touch interaction sent to the dropped gun","Success")
    else notify(jk,"Gun Grab",tostring(err),"Warning") end
end

-- 4. MAP TELEPORT
local function getLobbyModel(ws)
    for _, child in ipairs(ws:GetChildren()) do
        if (child:IsA("Model") or child:IsA("Folder")) and string.find(string.lower(child.Name), "lobby", 1, true) then return child end
    end
    for _, child in ipairs(ws:GetDescendants()) do
        if (child:IsA("Model") or child:IsA("Folder")) and string.find(string.lower(child.Name), "lobby", 1, true) then return child end
    end
    return nil
end
-- Resolves the standing CFrame of the map or lobby spawn; nil when nothing can be located.
local function destinationCFrame(ws, destination)
    local targetContainer
    if destination == "Lobby" then
        targetContainer = getLobbyModel(ws)
    else
        targetContainer = ws:FindFirstChild("CoinContainer", true) or getMapRoot(ws)
    end
    local targetPart
    if targetContainer then
        if targetContainer:IsA("BasePart") then targetPart = targetContainer
        else
            local spawns = targetContainer:FindFirstChild("Spawns")
            targetPart = (spawns and spawns:FindFirstChildWhichIsA("BasePart", true)) or targetContainer:FindFirstChildWhichIsA("BasePart", true)
        end
        if not targetPart and targetContainer.Parent then targetPart = targetContainer.Parent:FindFirstChildWhichIsA("BasePart", true) end
    end
    return targetPart and (targetPart.CFrame * CFrame.new(0, 3, 0)) or nil
end
local function teleportTo(env, destination)
    local jk = env.Jkrouzt
    local player, ws = jk.Services.Players.LocalPlayer, jk.Services.Workspace
    local root = getRoot(player)
    if not root then notify(jk,"Teleport","Character root not found","Warning"); return end
    local cframe = destinationCFrame(ws, destination)
    if not cframe then notify(jk,"Teleport","No "..string.lower(destination).." destination found","Warning"); return end
    root.CFrame = cframe
    notify(jk,"Teleport","Teleported to "..string.lower(destination),"Success")
end
local function mapTeleport(env) teleportTo(env, "Map") end
local function lobbyTeleport(env) teleportTo(env, "Lobby") end

-- 5. COINS ESP
local function coinsESP(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local ws = jk.Services.Workspace
    local folder = scope:Instance(Instance.new("Folder"))
    folder.Name, folder.Parent = "JkrouztMM2CoinsESP", ws
    local tracked = {}
    local function isCollectible(inst)
        return inst:IsA("BasePart") and inst.Name == "Coin_Server" and inst:GetAttribute("Collected") ~= true
    end
    local function remove(coin)
        local marker = tracked[coin]
        if marker then tracked[coin] = nil; marker:Destroy() end
    end
    local function add(inst)
        if tracked[inst] or not isCollectible(inst) then return end
        local marker = Instance.new("BoxHandleAdornment")
        marker.Name, marker.Adornee = "JkrouztCoinAdornment", inst
        marker.Size = Vector3.new(math.max(inst.Size.X,1.25), math.max(inst.Size.Y,1.25), math.max(inst.Size.Z,1.25))
        marker.Color3, marker.Transparency = Color3.fromRGB(255,220,55), 0.12
        marker.AlwaysOnTop, marker.ZIndex, marker.Parent = true, 10, folder
        tracked[inst] = marker
    end
    local function scan(container)
        for _, inst in ipairs(container:GetDescendants()) do add(inst) end
    end
    scan(ws)
    scope:Connect(ws.DescendantAdded, function(inst)
        add(inst)
        if inst.Name == "CoinContainer" then scan(inst) end
    end)
    scope:Connect(ws.DescendantRemoving, remove)
    scope:Spawn(function()
        while true do
            for coin in pairs(tracked) do if not coin.Parent or not isCollectible(coin) then remove(coin) end end
            scan(ws)
            task.wait(0.75)
        end
    end)
    scope:OnCleanup(function() for coin in pairs(tracked) do remove(coin) end end)
end

-- 6. COINS SAFE FARM
-- Tween-based farm (restored from V2.24.5 M9). Travel speed is a fixed 20 studs per second.
local COIN_FARM_SPEED = 20
local function getCoinBagCount(player)
    local gui = player and player:FindFirstChildOfClass("PlayerGui")
    if not gui then return nil end
    for _, inst in ipairs(gui:GetDescendants()) do
        if inst:IsA("TextLabel") or inst:IsA("TextButton") then
            local text = tostring(inst.Text or "")
            local current, maximum = text:match("(%d+)%s*/%s*(%d+)")
            if current and tonumber(maximum) == 40 then return tonumber(current) end
            if text:lower():find("coin bag", 1, true) then
                local amount = text:match("(%d+)")
                if amount then return tonumber(amount) end
            end
        end
    end
    return nil
end
local function roundIsActive(ws)
    return ws:FindFirstChild("CoinContainer", true) ~= nil or getMapRoot(ws) ~= nil
end
local function safeFarm(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local ws, players = jk.Services.Workspace, jk.Services.Players
    local localPlayer, tweenService = players.LocalPlayer, jk.Services.TweenService
    local farm = {phase="idle", tween=nil, noclip={}, parked=false, running=true, lastSafeCFrame=nil, fallNotified=false, unreachable={}}
    local function stopTween()
        if farm.tween then pcall(function() farm.tween:Cancel() end); farm.tween=nil end
    end
    local function restoreNoclip()
        for part, old in pairs(farm.noclip) do
            if part and part.Parent then part.CanCollide = old end
        end
        table.clear(farm.noclip)
    end
    local function setNoclip(character, enabled)
        if not character then return end
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") then
                if enabled then
                    if farm.noclip[part] == nil then farm.noclip[part] = part.CanCollide end
                    part.CanCollide = false
                elseif farm.noclip[part] ~= nil then
                    part.CanCollide = farm.noclip[part]; farm.noclip[part] = nil
                end
            end
        end
    end
    local function teleportMapOrLobby()
        if roundIsActive(ws) then mapTeleport({Jkrouzt=jk}) else lobbyTeleport({Jkrouzt=jk}) end
        farm.parked = false
    end
    local function parkAtOrigin()
        stopTween()
        local root = getRoot(localPlayer)
        if root then root.CFrame = CFrame.new(0,0,0); farm.parked=true end
    end
    scope:OnCleanup(function()
        farm.running = false
        stopTween()
        restoreNoclip()
        if (farm.phase == "waiting_full" or farm.phase == "waiting_round") and farm.parked then teleportMapOrLobby() end
    end)
    scope:Spawn(function()
        while true do
            local root, character = getRoot(localPlayer), localPlayer.Character
            local bagCount = getCoinBagCount(localPlayer)
            local full = bagCount ~= nil and bagCount >= 40
            local activeRound = roundIsActive(ws)
            if not activeRound then
                farm.phase = "waiting_round"
                stopTween()
                restoreNoclip()
                if root and not farm.parked then parkAtOrigin() end
                task.wait(0.8)
            elseif full then
                farm.phase = "waiting_full"
                stopTween(); restoreNoclip()
                if root and not farm.parked then parkAtOrigin() end
                task.wait(0.8)
            else
                if farm.parked then
                    mapTeleport({Jkrouzt=jk})
                    farm.parked = false
                end
                farm.phase = "collecting"
                local roles = getRoles(jk)
                local murderer
                if roles then
                    for name, role in pairs(roles) do
                        if role == "Murderer" then murderer = players:FindFirstChild(name); break end
                    end
                end
                local mRoot = getRoot(murderer)
                local best, bestDistance
                local now = os.clock()
                for coin, untilTime in pairs(farm.unreachable) do
                    if not coin.Parent or untilTime <= now then farm.unreachable[coin] = nil end
                end
                if root then
                    for _, coin in ipairs(findCoins(ws)) do
                        local safe = not (mRoot and alive(murderer) and (coin.Position-mRoot.Position).Magnitude < 28)
                        local notBlocked = not farm.unreachable[coin]
                        local dist = (coin.Position-root.Position).Magnitude
                        if safe and notBlocked and (not best or dist < bestDistance) then best, bestDistance = coin, dist end
                    end
                end
                if best and root then
                    if root.Position.Y > ws.FallenPartsDestroyHeight + 20 then farm.lastSafeCFrame = root.CFrame end
                    setNoclip(character, true)
                    stopTween()
                    local destination = best.Position + Vector3.new(0,1.5,0)
                    local travelStart, arrived, fell = os.clock(), false, false
                    if root.Position.Y > ws.FallenPartsDestroyHeight + 20 and (getHumanoid(localPlayer).FloorMaterial ~= Enum.Material.Air) then
                        farm.lastSafeCFrame = root.CFrame
                    end
                    while farm.running and best.Parent and os.clock()-travelStart < 18 do
                        local currentRoot = getRoot(localPlayer)
                        local humanoid = getHumanoid(localPlayer)
                        if not currentRoot then break end
                        local remaining = (destination-currentRoot.Position).Magnitude
                        if remaining <= 2.5 then arrived = true; break end
                        local count = getCoinBagCount(localPlayer)
                        if count and count >= 40 then break end
                        -- Noclip can let the character fall through the map; interrupt immediately and recover directly.
                        if currentRoot.Position.Y < ws.FallenPartsDestroyHeight + 35 or (farm.lastSafeCFrame and currentRoot.Position.Y < farm.lastSafeCFrame.Position.Y - 18 and humanoid and humanoid.FloorMaterial == Enum.Material.Air and currentRoot.AssemblyLinearVelocity.Y < -25) then
                            fell = true
                            stopTween()
                            restoreNoclip()
                            if farm.lastSafeCFrame then
                                currentRoot.CFrame = farm.lastSafeCFrame + Vector3.new(0,3,0)
                                currentRoot.AssemblyLinearVelocity = Vector3.zero
                                currentRoot.AssemblyAngularVelocity = Vector3.zero
                                notify(jk, "Coin Farm", "Fall detected — recovered to the last safe position", "Warning", 4)
                            else
                                notify(jk, "Coin Farm", "Fall detected, but no safe position was recorded", "Warning", 4)
                            end
                            break
                        end
                        if humanoid and humanoid.FloorMaterial ~= Enum.Material.Air and currentRoot.Position.Y > ws.FallenPartsDestroyHeight + 20 then
                            farm.lastSafeCFrame = currentRoot.CFrame
                        end
                        setNoclip(localPlayer.Character, true)
                        local speed = COIN_FARM_SPEED
                        local segmentDistance = math.min(remaining, math.max(3, speed*0.18))
                        local segmentTarget = currentRoot.Position:Lerp(destination, segmentDistance/remaining)
                        local duration = math.max(segmentDistance/speed, 0.05)
                        farm.tween = tweenService:Create(currentRoot, TweenInfo.new(duration, Enum.EasingStyle.Linear), {CFrame=CFrame.new(segmentTarget, segmentTarget+currentRoot.CFrame.LookVector)})
                        farm.tween:Play()
                        local segmentStart = os.clock()
                        while farm.running and farm.tween and os.clock()-segmentStart < duration do
                            setNoclip(localPlayer.Character, true)
                            local currentCount = getCoinBagCount(localPlayer)
                            if currentCount and currentCount >= 40 then break end
                            task.wait(0.025)
                        end
                        stopTween()
                    end
                    stopTween()
                    local currentRoot = getRoot(localPlayer)
                    if not fell and arrived and currentRoot and best.Parent and (best.Position-currentRoot.Position).Magnitude <= 7 then
                        touchPickup(currentRoot,best)
                    elseif not fell and best.Parent and currentRoot and os.clock()-travelStart >= 17 then
                        -- Unreachable coins used to be selected again immediately, causing a fall/retry loop.
                        -- Mark the coin as temporarily skipped and reposition 75% of the way toward it.
                        local direction = best.Position-currentRoot.Position
                        if direction.Magnitude > 4 then
                            local partial = currentRoot.Position + direction*0.75
                            currentRoot.CFrame = CFrame.new(partial + Vector3.new(0,3,0), best.Position)
                            currentRoot.AssemblyLinearVelocity = Vector3.zero
                            currentRoot.AssemblyAngularVelocity = Vector3.zero
                            farm.unreachable[best] = os.clock()+8
                            notify(jk, "Coin Farm", "Coin unreachable — moved 75% closer and will retry after a short cooldown", "Warning", 4)
                        else
                            farm.unreachable[best] = os.clock()+8
                            notify(jk, "Coin Farm", "Coin unreachable — temporarily skipping it to prevent retry loops", "Warning", 4)
                        end
                    end
                    restoreNoclip()
                    task.wait(0.08)
                else
                    stopTween(); restoreNoclip(); task.wait(0.35)
                end
            end
        end
    end)
end

-- 7. KILL AURA (MURDERER)
local function killAura(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player, players = jk.Services.Players.LocalPlayer, jk.Services.Players
    scope:Spawn(function()
        while true do
            local knife = getKnife(player)
            local root = getRoot(player)
            local roles = getRoles(jk)
            local events = getKnifeEvents(knife)
            local touched = events and events:FindFirstChild("HandleTouched")
            local stabbed = events and events:FindFirstChild("KnifeStabbed")
            if knife and root and touched and roles and roles[player.Name] == "Murderer" then
                for _, target in ipairs(players:GetPlayers()) do
                    if target ~= player and alive(target) then
                        local tRoot = getRoot(target)
                        if tRoot and (tRoot.Position-root.Position).Magnitude <= 14 then
                            pcall(function()
                                touched:FireServer(tRoot)
                                if stabbed then stabbed:FireServer() end
                            end)
                            break
                        end
                    end
                end
            end
            task.wait(0.2)
        end
    end)
end

-- 8. SILENT AIM (HAVE GUN)
-- When enabled, equipped Gun calls the reference Shoot endpoint toward the current murderer position.
local function silentAim(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local announced = false
    scope:Spawn(function()
        while true do
            local character = player.Character
            local gun = character and character:FindFirstChild("Gun")
            local root = getRoot(player)
            local murderer = findRolePlayer(jk, "Murderer")
            local targetRoot = getRoot(murderer)
            local shoot = getGunRemote(gun)
            if gun and shoot and shoot:IsA("RemoteEvent") and root and targetRoot and alive(murderer) then
                local origin = getGunOrigin(root)
                local targetPosition = targetRoot.Position
                local ok, err = pcall(function() shoot:FireServer(origin, CFrame.new(targetPosition)) end)
                if ok and not announced then
                    announced = true
                    notify(jk,"Silent Aim","Gun equipped: dynamic auto-shot enabled","Success")
                elseif not ok then
                    notify(jk,"Silent Aim","Shoot call failed: "..tostring(err),"Warning")
                    task.wait(0.5)
                end
                task.wait(0.22)
            else
                announced = false
                task.wait(0.12)
            end
        end
    end)
end

-- 9. KILL ALL (MURDERER)
local function killAll(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player, players = jk.Services.Players.LocalPlayer, jk.Services.Players
    scope:Spawn(function()
        while true do
            local knife = getKnife(player)
            local root = getRoot(player)
            local roles = getRoles(jk)
            local events = getKnifeEvents(knife)
            local touched = events and events:FindFirstChild("HandleTouched")
            local stabbed = events and events:FindFirstChild("KnifeStabbed")
            if knife and root and touched and roles and roles[player.Name] == "Murderer" then
                for _, target in ipairs(players:GetPlayers()) do
                    if target ~= player and alive(target) then
                        local tRoot = getRoot(target)
                        if tRoot then
                            pcall(function()
                                touched:FireServer(tRoot)
                                if stabbed then stabbed:FireServer() end
                            end)
                            task.wait(0.08)
                        end
                    end
                end
            end
            task.wait(0.35)
        end
    end)
end

-- 10. SHOOT MURDERER (HAVE GUN)
local function shootMurderer(env)
    local jk = env.Jkrouzt
    local player = jk.Services.Players.LocalPlayer
    local murderer = findRolePlayer(jk,"Murderer")
    if not murderer then notify(jk,"Shoot Murderer","No living murderer role was returned by GetPlayerData","Warning"); return end
    local gun = getGunTool(player)
    local targetRoot, localRoot = getRoot(murderer), getRoot(player)
    local shoot = getGunRemote(gun)
    if not gun or not shoot or not shoot:IsA("RemoteEvent") or not targetRoot or not localRoot then
        notify(jk,"Shoot Murderer","Equipped Gun.Shoot RemoteEvent or character root unavailable","Warning")
        return
    end
    local oldCFrame = localRoot.CFrame
    local ok, err = pcall(function()
        -- Place behind the target at a configurable, non-overlapping distance, then flick back.
        local liveTarget = getRoot(murderer)
        if not liveTarget then error("murderer root disappeared") end
        local behind = liveTarget.Position - liveTarget.CFrame.LookVector * 10 + Vector3.new(0, 1.5, 0)
        localRoot.CFrame = CFrame.lookAt(behind, liveTarget.Position)
        task.wait(0.08)
        liveTarget = getRoot(murderer)
        local currentRoot = getRoot(player)
        if not liveTarget or not currentRoot then error("target or local root disappeared during flick") end
        local attachment = currentRoot:FindFirstChild("GunRaycastAttachment")
        local origin = attachment and attachment.WorldCFrame or currentRoot.CFrame
        shoot:FireServer(origin, CFrame.new(liveTarget.Position))
        task.wait(0.04)
    end)
    local restoredRoot = getRoot(player)
    if restoredRoot then
        restoredRoot.CFrame = oldCFrame
        restoredRoot.AssemblyLinearVelocity = Vector3.zero
        restoredRoot.AssemblyAngularVelocity = Vector3.zero
    end
    if ok then notify(jk,"Shoot Murderer","Behind-target shot sent; returned to your previous position","Success")
    else notify(jk,"Shoot Murderer","Shot failed: "..tostring(err).."; previous position restored","Warning") end
end

return {
    {
        Name="MM2RolePlayerESP", Description="Player labels and role-colored highlights using GetPlayerData",
        Category="MM2", Type="Feature", DefaultState=false, RequiredCapabilities={"Rendering"},
        UI={Control="Toggle"}, Start=roleESP,
    },
    {
        Name="MM2GunESP", Description="expanded MM2 feature set: highlight and label Workspace GunDrop objects",
        Category="MM2", Type="Feature", DefaultState=false, RequiredCapabilities={"Rendering"},
        UI={Control="Toggle"}, Start=gunESP,
    },
    {
        Name="MM2GunGrab", Description="Trigger the reference touch-interaction pickup for GunDrop",
        Category="MM2", Type="Feature", DefaultState=false,
        UI={Control="Button", Label="GRAB GUN", Width=110, OnClick=function()
            if grabRuntime then grabGun({Jkrouzt=grabRuntime}) end
        end},
        Init=function(env) grabRuntime = env.Jkrouzt end,
    },
    {
        Name="MM2MapTeleport", Description="Teleport to the detected active map root",
        Category="MM2", Type="Feature", DefaultState=false,
        UI={Control="Button", Label="TELEPORT TO MAP", Width=140, OnClick=function()
            if teleportRuntime then mapTeleport({Jkrouzt=teleportRuntime}) end
        end},
        Init=function(env) teleportRuntime = env.Jkrouzt end,
    },
    {
        Name="MM2LobbyTeleport", Description="Teleport to the detected lobby using the reference hierarchy",
        Category="MM2", Type="Feature", DefaultState=false,
        UI={Control="Button", Label="TELEPORT TO LOBBY", Width=150, OnClick=function()
            if teleportRuntime then lobbyTeleport({Jkrouzt=teleportRuntime}) end
        end},
        Init=function(env) teleportRuntime = env.Jkrouzt end,
    },
    {
        Name="MM2CoinsESP", Description="Highlight actual Coin_Server collectible parts",
        Category="MM2", Type="Feature", DefaultState=false, RequiredCapabilities={"Rendering"},
        UI={Control="Toggle"}, Start=coinsESP,
    },
    {
        Name="MM2CoinsSafeFarm", Description="Tween-based coin farm at a fixed 20 studs per second with fall recovery and a 75%-distance fallback for unreachable coins; parks when the bag is full",
        Category="MM2", Type="Feature", DefaultState=false, Start=safeFarm, UI={Control="Toggle"},
    },
    {
        Name="MM2KillAura", Description="Murderer-side knife touch loop from reference event names",
        Category="MM2", Type="Feature", DefaultState=false, Start=killAura, UI={Control="Toggle"},
    },
    {
        Name="MM2SilentAim", Description="On a user Gun.Shoot attempt, dynamically redirect target to the current murderer position",
        Category="MM2", Type="Feature", DefaultState=false, Start=silentAim, UI={Control="Toggle"},
    },
    {
        Name="MM2KillAll", Description="Murderer-side knife event loop across living players",
        Category="MM2", Type="Feature", DefaultState=false, Start=killAll, UI={Control="Toggle"},
    },
    {
        Name="MM2ShootMurderer", Description="Send the reference gun shot endpoint toward the living murderer",
        Category="MM2", Type="Feature", DefaultState=false,
        UI={Control="Button", Label="SHOOT MURDERER", Width=145, OnClick=function()
            if shootRuntime then shootMurderer({Jkrouzt=shootRuntime}) end
        end},
        Init=function(env) shootRuntime = env.Jkrouzt end,
    },


}
