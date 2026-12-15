-- Hide and Seek Extreme: seeker awareness, credit collection, seeker tools and a local safe cage.
-- Spectating is delegated to the existing Universal Spectate module.
local runtime
local catchLifetime

local CAGE_PATH = "modules.HideSeekSafeCage.enabled"
local CAGE_STATUS_PATH = "runtime.hideseek.cage"
local CREDIT_REVISIT_SECONDS = 30

local function getSeeker(players)
    for _, player in ipairs(players:GetPlayers()) do
        local character = player.Character
        if character and character:FindFirstChild("ItScript") then
            return player
        end
    end
    return nil
end

local function getRoot(character)
    return character and (character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("Torso")
        or character:FindFirstChild("UpperTorso"))
end

local function isAlive(character)
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    return humanoid ~= nil and humanoid.Health > 0
end

local function notify(title, message, level)
    if runtime and runtime.UI then
        runtime.UI:Notify(title, message, level or "Info", 4)
    end
end

-- Credit collection ---------------------------------------------------------

local function collectCreditsOnce(jk, player, visitedParts)
    local character = player and player.Character
    local root = getRoot(character)
    if not character or not isAlive(character) or not root then
        return 0, "A living character is required"
    end

    if getSeeker(jk.Services.Players) == player then
        return 0, "Paused while you are the seeker"
    end

    -- The game freezes players between rounds; do nothing until you can move.
    if root.Anchored then
        return 0
    end

    local gameObjects = jk.Services.Workspace:FindFirstChild("GameObjects")
    if not gameObjects then
        return 0, "Workspace.GameObjects was not found"
    end

    local origin = root.CFrame
    local visited = 0
    for _, object in ipairs(gameObjects:GetChildren()) do
        if player.Character ~= character or not isAlive(character)
            or getSeeker(jk.Services.Players) == player then
            return visited
        end
        local lastVisit = visitedParts[object]
        if object.Parent and object:IsA("BasePart")
            and string.find(object.Name, "Credit", 1, true)
            and (not lastVisit or os.clock() - lastVisit >= CREDIT_REVISIT_SECONDS) then
            local ok = pcall(function()
                root.CFrame = object.CFrame
            end)
            if ok then
                visitedParts[object] = os.clock()
                visited += 1
                task.wait(0.12)
            end
        end
    end

    -- Put the character back where the pass started instead of leaving it at the last Credit.
    if visited > 0 and player.Character == character and isAlive(character)
        and getSeeker(jk.Services.Players) ~= player then
        pcall(function()
            root.CFrame = origin
        end)
    end
    return visited
end

local function automaticCreditCollection(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local lastNotice = 0
    local visitedParts = setmetatable({}, { __mode = "k" })

    scope:Spawn(function()
        while true do
            if getSeeker(jk.Services.Players) == player then
                if os.clock() - lastNotice >= 8 then
                    notify("Hide and Seek Extreme", "Automatic collection paused while you are the seeker", "Info")
                    lastNotice = os.clock()
                end
                task.wait(1)
            else
                local _, reason = collectCreditsOnce(jk, player, visitedParts)
                if reason and os.clock() - lastNotice >= 8 then
                    notify("Hide and Seek Extreme", reason, "Warning")
                    lastNotice = os.clock()
                end
                -- Re-scan periodically so newly spawned Credit parts are picked up.
                task.wait(1.5)
            end
        end
    end)
end

-- Seeker awareness ----------------------------------------------------------

local function spectateSeeker()
    local jk = runtime
    if not jk then return end
    local seeker = getSeeker(jk.Services.Players)
    if not seeker then
        notify("Hide and Seek Extreme", "No player currently has ItScript", "Warning")
        return
    end
    -- Reuse Universal Spectate so this pack does not create a second camera controller.
    jk.State:Set("runtime.spectate.requestedUser", seeker.Name)
    jk.State:Set("modules.Spectate.enabled", true)
    notify("Hide and Seek Extreme", "Spectating seeker: " .. seeker.Name, "Success")
end

local function seekerHighlight(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local currentCharacter, currentHighlight

    local function clear()
        if currentHighlight then
            pcall(function() currentHighlight:Destroy() end)
        end
        currentCharacter, currentHighlight = nil, nil
    end

    scope:OnCleanup(clear)
    scope:Spawn(function()
        while true do
            local seeker = getSeeker(jk.Services.Players)
            local character = seeker and seeker.Character
            -- Rebuild when the seeker changes or the highlight was removed by the game.
            if character ~= currentCharacter or (currentHighlight and not currentHighlight.Parent) then
                clear()
                if character then
                    local highlight = Instance.new("Highlight")
                    highlight.Name = "JkrouztHideSeekSeeker"
                    highlight.Adornee = character
                    highlight.FillColor = Color3.fromRGB(255, 72, 82)
                    highlight.OutlineColor = Color3.fromRGB(255, 190, 85)
                    highlight.FillTransparency = 0.72
                    highlight.OutlineTransparency = 0.05
                    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    highlight.Parent = character
                    currentCharacter, currentHighlight = character, highlight
                end
            end
            task.wait(0.35)
        end
    end)
end

-- Seeker tools --------------------------------------------------------------

local catching, cancelCatch = false, false

local function catchAllPlayers()
    local jk = runtime
    if not jk or not catchLifetime then return end
    if catching then
        notify("Catch all", "Already running", "Warning")
        return
    end
    local players = jk.Services.Players
    local player = players.LocalPlayer
    if getSeeker(players) ~= player then
        notify("Catch all", "Only available while you are the seeker", "Warning")
        return
    end
    local character = player.Character
    local root = getRoot(character)
    if not character or not root or not isAlive(character) then
        notify("Catch all", "A living character is required", "Warning")
        return
    end

    catching, cancelCatch = true, false
    catchLifetime:Spawn(function()
        local origin = root.CFrame
        local reached, aborted = 0, false
        local ok, err = pcall(function()
            for _, target in ipairs(players:GetPlayers()) do
                if cancelCatch or player.Character ~= character or not isAlive(character)
                    or getSeeker(players) ~= player then
                    aborted = true
                    break
                end
                local targetRoot = target ~= player and isAlive(target.Character) and getRoot(target.Character)
                if targetRoot then
                    root.CFrame = targetRoot.CFrame
                    reached += 1
                    task.wait(0.15)
                end
            end
        end)
        catching = false
        if not ok then
            notify("Catch all", "Stopped: " .. tostring(err), "Warning")
            return
        end
        if not aborted and player.Character == character and isAlive(character)
            and getSeeker(players) == player then
            pcall(function() root.CFrame = origin end)
        end
        notify("Catch all", string.format("Visited %d player%s%s", reached, reached == 1 and "" or "s",
            aborted and " (stopped early)" or ""), aborted and "Warning" or "Success")
    end)
end

local function stopCatchAll()
    if catching then
        cancelCatch = true
    else
        notify("Catch all", "Nothing is running", "Info")
    end
end

-- Local safe cage -----------------------------------------------------------
-- Builds a small cage that exists only on your client, far from the map, and keeps you inside
-- it. Turning the toggle off (or becoming the seeker) takes you out and returns you to where
-- you were standing.

local function buildCage(parentFolder, center)
    local specs = {
        { Vector3.new(0, 0, 0), Vector3.new(10, 1, 10) },  -- floor
        { Vector3.new(5, 5, 0), Vector3.new(1, 10, 10) },  -- east wall
        { Vector3.new(-5, 5, 0), Vector3.new(1, 10, 10) }, -- west wall
        { Vector3.new(0, 5, -5), Vector3.new(10, 10, 1) }, -- north wall
        { Vector3.new(0, 5, 5), Vector3.new(10, 10, 1) },  -- south wall
        { Vector3.new(0, 10, 0), Vector3.new(10, 1, 10) }, -- ceiling
    }
    for index, spec in ipairs(specs) do
        local part = Instance.new("Part")
        part.Name = "CagePart" .. index
        part.Anchored = true
        part.Transparency = 0.4
        part.Color = Color3.fromRGB(79, 79, 79)
        part.Size = spec[2]
        part.Position = center + spec[1]
        part.Parent = parentFolder
    end
end

local function safeCage(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local players = jk.Services.Players
    local player = players.LocalPlayer
    local function setStatus(text) jk.State:Set(CAGE_STATUS_PATH, text) end

    local character = player.Character
    local root = getRoot(character)
    if not character or not root or not isAlive(character) then
        error("A living character is required", 0)
    end
    if getSeeker(players) == player then
        error("You are the seeker; the cage is for hiders", 0)
    end

    local center = Vector3.new(math.random(-50000, 50000), math.random(300, 1200), math.random(-50000, 50000))
    local cageCFrame = CFrame.new(center + Vector3.new(0, 4, 0))
    local origin = root.CFrame

    local folder = Instance.new("Folder")
    folder.Name = "JkrouztHideSeekCage"
    buildCage(folder, center)
    folder.Parent = jk.Services.Workspace
    scope:Instance(folder)

    -- Registered after the folder, so it runs first on cleanup: leave the cage, then remove it.
    scope:OnCleanup(function()
        setStatus("Out")
        local currentRoot = getRoot(player.Character)
        if player.Character == character and isAlive(character) and currentRoot then
            pcall(function() currentRoot.CFrame = origin end)
        end
    end)

    root.CFrame = cageCFrame
    setStatus("In cage")

    local function requestLeave(message)
        notify("Hide and Seek Extreme", message, "Info")
        -- Deferred so Stop does not cancel the thread that is asking for it.
        task.defer(function() jk.State:Set(CAGE_PATH, false) end)
    end

    scope:Spawn(function()
        while true do
            task.wait(0.4)
            local currentRoot = getRoot(player.Character)
            if player.Character ~= character or not isAlive(character) or not currentRoot then
                requestLeave("Cage closed after respawn")
                return
            end
            if getSeeker(players) == player then
                requestLeave("You became the seeker; leaving the cage")
                return
            end
            if (currentRoot.Position - cageCFrame.Position).Magnitude > 12 then
                pcall(function() currentRoot.CFrame = cageCFrame end)
            end
        end
    end)
end

-- Boombox panel -------------------------------------------------------------

local function boomboxPanel(env)
    local jk, scope = env.Jkrouzt, env.Scope
    local player = jk.Services.Players.LocalPlayer
    local original = setmetatable({}, { __mode = "k" }) -- frame -> Visible value before this module
    local warned = false

    scope:OnCleanup(function()
        for frame, visible in pairs(original) do
            pcall(function() frame.Visible = visible end)
        end
    end)

    scope:Spawn(function()
        while true do
            local gui = player:FindFirstChildOfClass("PlayerGui")
            local main = gui and gui:FindFirstChild("MainGui")
            local frame = main and main:FindFirstChild("BoomboxFrame")
            if frame and frame:IsA("GuiObject") then
                if original[frame] == nil then
                    original[frame] = frame.Visible
                end
                frame.Visible = true
            elseif not warned then
                warned = true
                notify("Hide and Seek Extreme", "MainGui.BoomboxFrame was not found yet", "Warning")
            end
            task.wait(0.4)
        end
    end)
end

return {
    {
        Name = "HideSeekSeekerHighlight",
        Description = "Highlights the character carrying the game's ItScript; removes only its own highlight",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle" },
        Start = seekerHighlight,
    },
    {
        Name = "HideSeekAutoCollectCredits",
        Description = "Automatically visits Credit parts and returns you to where the pass began; pauses whenever you are the seeker",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle", Label = "AUTO COLLECT CREDITS" },
        Start = automaticCreditCollection,
        Init = function(env) runtime = env.Jkrouzt end,
    },
    {
        Name = "HideSeekSpectateSeeker",
        Description = "Targets the current seeker through the existing Universal Spectate controller",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        UI = { Control = "Button", Label = "SPECTATE SEEKER", Width = 150, OnClick = spectateSeeker },
        Init = function(env) runtime = env.Jkrouzt end,
    },
    {
        Name = "HideSeekCatchAll",
        Description = "Seeker only: visits every other living player in turn to tag them, then returns you to your starting spot",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        UI = {
            Control = "Group", Title = "Catch All · Seeker only", Gap = 6, Width = 250,
            Controls = {
                { Caption = "Catch every player", Control = "Button", Label = "CATCH ALL", Width = 110, OnClick = catchAllPlayers },
                { Caption = "Stop catching", Control = "Button", Label = "STOP", Width = 80, OnClick = stopCatchAll },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            catchLifetime = env.Lifetime
        end,
    },
    {
        Name = "HideSeekSafeCage",
        Description = "Moves you into a private cage that only exists on your client; turn it off to get out and return to your spot",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        DefaultState = false,
        UI = {
            Control = "Group", Title = "Safe Cage", Gap = 6, Width = 250,
            Controls = {
                { Caption = "In cage", Control = "Toggle", Width = 62 },
                { Caption = "Cage state", Control = "Status", Tone = "Info", Width = 150, StatePath = CAGE_STATUS_PATH },
            },
        },
        Init = function(env)
            runtime = env.Jkrouzt
            if env.Jkrouzt.State:Get(CAGE_STATUS_PATH) == nil then
                env.Jkrouzt.State:Set(CAGE_STATUS_PATH, "Out")
            end
        end,
        Start = safeCage,
    },
    {
        Name = "HideSeekBoombox",
        Description = "Keeps the game's boombox panel visible on your screen; playback is still decided by the server",
        Category = "Hide and Seek Extreme",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle", Label = "BOOMBOX PANEL" },
        Start = boomboxPanel,
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
