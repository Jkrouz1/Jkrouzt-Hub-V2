-- Brookhaven Seat Catch: uses a held seat-bearing item (Couch by default, or any held Bed/Cart/etc. tool with a
-- Seat or VehicleSeat inside it) to really move another player, not just a local illusion.
--
-- How it works: a Seat/VehicleSeat auto-sits any Humanoid whose part touches it (built into the engine, the same
-- way sitting on any normal seat in-game works) — no remote call is needed for that part. While a tool is equipped
-- in your hand, the server treats you as its physics owner, so moving your own character for real drags the tool,
-- its seat, and anyone welded to that seat along with it — genuinely, not just on your screen.
--
-- Two things that field testing showed and this module corrects for:
-- 1. Resting the seat exactly on top of the target's body does not reliably seat them — a seat only sits a
--    Humanoid on a fresh Touched event, and a single teleport into an already-overlapping position may never fire
--    one. So the seat is jogged up/down and forward/back around the target repeatedly until a touch actually lands.
-- 2. Your own character's CFrame only reaches the server on its own replication tick (a few times a second). A
--    teleport-there-then-teleport-back sequence done faster than that tick can mean the server only ever sees the
--    final (origin) position, so the target appears to simply follow you back instead of staying at the
--    destination. Every move below is followed by several RunService.Heartbeat waits so the server has time to see
--    it, and the target's real position is checked afterward to confirm the move actually took.
local ctx = ...
local runtime

local function notify(text, level, duration) if runtime and runtime.UI then runtime.UI:Notify("Seat Catch", text, level or "Info", duration or 4) end end
local function me() return runtime.Services.Players.LocalPlayer end
local function root(player)
    local char = player and player.Character
    return char and char:FindFirstChild("HumanoidRootPart")
end
local function humanoidOf(player)
    local char = player and player.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end
local function zeroVelocity(part) part.AssemblyLinearVelocity, part.AssemblyAngularVelocity = Vector3.zero, Vector3.zero end
local function waitTicks(n)
    local heartbeat = runtime.Services.RunService.Heartbeat
    for _ = 1, (n or 6) do heartbeat:Wait() end
end

local function targetOptions()
    local list = {}
    for _, p in ipairs(runtime.Services.Players:GetPlayers()) do if p ~= me() then list[#list + 1] = p.Name end end
    if #list == 0 then list = { "(no other players)" } end
    return list
end
local function pickedTarget()
    local name = tostring(runtime.State:Get("settings.brookhaven.catch.target") or "")
    local target = name ~= "" and runtime.Services.Players:FindFirstChild(name)
    return (target and target ~= me()) and target or nil
end

-- Any currently-equipped Tool that contains a Seat or VehicleSeat (Couch, Bed, Cart, or anything else held).
local function heldSeatTool()
    local char = me().Character
    if not char then return nil end
    for _, inst in ipairs(char:GetChildren()) do
        if inst:IsA("Tool") then
            local seat = inst:FindFirstChildWhichIsA("Seat", true) or inst:FindFirstChildWhichIsA("VehicleSeat", true)
            if seat then return inst, seat end
        end
    end
    return nil
end
local function isSeatedOn(targetHumanoid, seatPart)
    return targetHumanoid.SeatPart == seatPart or seatPart.Occupant == targetHumanoid
end

local LANDMARKS = {
    { "Hotel", Vector3.new(192, 4, 272) }, { "Urban Center", Vector3.new(136, 4, 117) },
    { "Criminal Area", Vector3.new(-119, -28, 235) }, { "Abandoned House", Vector3.new(986, 4, 63) },
    { "Agency Portal", Vector3.new(672, 4, -296) }, { "Hideout", Vector3.new(505, -75, 143) },
    { "School", Vector3.new(-312, 4, 211) }, { "Starting Point", Vector3.new(-26, 4, -23) },
}
local LANDMARK_NAMES = {}
for _, l in ipairs(LANDMARKS) do LANDMARK_NAMES[#LANDMARK_NAMES + 1] = l[1] end
local function landmarkPosition(name)
    for _, l in ipairs(LANDMARKS) do if l[1] == name then return l[2] end end
    return nil
end

local EFFECTS = { "Bring To Me", "Teleport To Landmark", "Send To Sky (Free Fall)", "Fling Away", "Send To Void" }
local CAUGHT_THRESHOLD = 8 -- studs of real movement that counts as "actually moved"

-- Jogs the seat around `anchor` (the target's live position, refreshed every pass) on two axes until the engine
-- registers a fresh touch and seats them, or the timeout elapses.
local function jogUntilSeated(placeSeatAt, targetRoot, targetHumanoid, seat, timeout)
    local deadline = os.clock() + (timeout or 3)
    local tick = 0
    while os.clock() < deadline do
        if isSeatedOn(targetHumanoid, seat) then return true end
        if not targetRoot.Parent then return false end
        tick += 1
        local vertical = (tick % 2 == 0) and 1.6 or -1.6
        local forwardBack = (math.floor(tick / 2) % 2 == 0) and 1.0 or -1.0
        placeSeatAt(targetRoot.Position + Vector3.new(forwardBack, vertical, 0))
        task.wait(0.07)
    end
    return isSeatedOn(targetHumanoid, seat)
end

-- Releases the tool so the seat (and the target still welded to it) is left behind: proper unequip first, then a
-- forced drop to workspace in case unequip only parented it back into your own Backpack (which would hide it).
local function releaseTool(tool)
    local hum = humanoidOf(me())
    if hum then pcall(function() hum:UnequipTools() end) end
    waitTicks(2)
    if tool.Parent ~= workspace then pcall(function() tool.Parent = workspace end) end
    local args = { "ClearAllTools" }
    pcall(function()
        game:GetService("ReplicatedStorage"):WaitForChild("RE"):WaitForChild("1Clea1rTool1s"):FireServer(unpack(args))
    end)
end

local function catchAndApply()
    local target = pickedTarget()
    if not target then return false, "pick a target first" end
    local localRoot = root(me())
    if not localRoot then return false, "your character is not ready" end
    local tool, seat = heldSeatTool()
    if not tool then return false, "equip a seat item first (Couch, Bed, Cart, or any held furniture with a seat)" end
    local targetRoot, targetHumanoid = root(target), humanoidOf(target)
    if not (targetRoot and targetHumanoid) then return false, "target has no living character" end
    if targetHumanoid.SeatPart and targetHumanoid.SeatPart ~= seat then return false, "target is already seated elsewhere" end

    local origin = localRoot.CFrame
    local beforePosition = targetRoot.Position
    local delta = origin:ToObjectSpace(seat.CFrame) -- fixed offset from your root to the seat while it's held
    local function placeSeatAt(worldPosition)
        local lr = root(me())
        if not lr then return false end
        lr.CFrame = CFrame.new(worldPosition) * delta:Inverse()
        zeroVelocity(lr)
        return true
    end
    local function restoreSelf()
        local lr = root(me())
        if lr then lr.CFrame = origin; zeroVelocity(lr) end
    end

    local ok, message = pcall(function()
        if not jogUntilSeated(placeSeatAt, targetRoot, targetHumanoid, seat, 3) then
            error("could not seat the target after several attempts — try a shorter range or a different held item", 0)
        end
        waitTicks(5) -- let the seating itself replicate before moving anywhere

        local effect = tostring(runtime.State:Get("settings.brookhaven.catch.effect") or EFFECTS[1])
        if effect == "Fling Away" then
            -- A short run of rising offsets, each held for a tick, builds real velocity on the target before release.
            local base = root(me()).Position
            for i = 1, 6 do
                placeSeatAt(base + Vector3.new(0, i * 14, 0))
                waitTicks(2)
            end
        else
            local destination
            if effect == "Bring To Me" then
                destination = origin.Position + origin.LookVector * -4
            elseif effect == "Teleport To Landmark" then
                local landmark = tostring(runtime.State:Get("settings.brookhaven.catch.landmark") or LANDMARK_NAMES[1])
                destination = landmarkPosition(landmark)
                if not destination then error("pick a landmark first", 0) end
                destination += Vector3.new(0, 4, 0)
            elseif effect == "Send To Sky (Free Fall)" then
                destination = Vector3.new(targetRoot.Position.X, 900, targetRoot.Position.Z)
            elseif effect == "Send To Void" then
                destination = Vector3.new(targetRoot.Position.X, -500, targetRoot.Position.Z)
            end
            placeSeatAt(destination)
        end
        waitTicks(10) -- give the server several frames to register the destination before anything else happens

        if not isSeatedOn(targetHumanoid, seat) then
            error("the target came loose before the drop; nothing was released", 0)
        end
        releaseTool(tool)
        waitTicks(8) -- let the drop itself replicate before you move away
    end)
    restoreSelf()
    if not ok then return false, tostring(message) end

    -- Confirm the target really ended up away from where it started, rather than trusting the sequence blindly.
    waitTicks(4)
    local moved = targetRoot.Parent and (targetRoot.Position - beforePosition).Magnitude >= CAUGHT_THRESHOLD
    if not moved then return false, "the target was not actually moved from its previous spot — it may have snapped back" end
    return true, "target moved"
end

local function button(caption, label, fn, width)
    return {
        Caption = caption, Control = "Button", Label = label, Width = width or 150,
        OnClick = function()
            local ok, reason = fn()
            if ok then notify("Target moved and confirmed away from its last spot", "Success")
            else notify(tostring(reason), "Warning", 5) end
        end,
    }
end

local controls = {
    { Caption = "Target", Control = "Dropdown", StatePath = "settings.brookhaven.catch.target", Value = "", Options = targetOptions, Width = 170 },
    { Caption = "Effect", Control = "Dropdown", StatePath = "settings.brookhaven.catch.effect", Value = EFFECTS[1], Options = EFFECTS, Width = 180 },
    { Caption = "Landmark (for Teleport To Landmark)", Control = "Dropdown", StatePath = "settings.brookhaven.catch.landmark", Value = LANDMARK_NAMES[1], Options = LANDMARK_NAMES, Width = 180 },
    button("Catch", "CATCH TARGET + APPLY EFFECT", catchAndApply, 210),
}

return {
    {
        Name = "BrookhavenSeatCatch",
        Description = "Hold a seat item (Couch, Bed, Cart, etc.), seat the picked target on it, apply an effect, drop the item, and return to your spot",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Seat Catch", Collapsible = true, Collapsed = false, Controls = controls },
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
