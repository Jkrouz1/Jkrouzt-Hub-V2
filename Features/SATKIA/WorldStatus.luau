-- SATKIA player-facing world status: Pack-a-Punch, round/role, Personnel progress, and badge ownership.
local runtime

local PLACE_MODES = {
    [155382109] = "Main Menu / Lobby",
    [2092166489] = "Classic Mode",
    [5740483929] = "Hard Classic Mode",
    [3182083477] = "Extreme Classic Mode",
    [2092167559] = "Killer Mode",
    [4678052190] = "Juggernaut Mode",
    [1076129670] = "Infection Mode",
    [2675280735] = "Endless Survival",
    [6054929905] = "Boss Rush Mode",
    [3508248007] = "Area 51 Storming",
    [4631179692] = "Killhouse",
    [10886353373] = "Update Migration",
}
local BADGES = {
    {"Attacker",321591104},{"Assailant",321860018},{"Assaulter",347558876},
    {"Marauder",2124826573},{"Atomic Bomb",319873326},{"Helpful Killers",327809763},
    {"Boredom",2126897030},{"The Way Out",344478519},{"Giant Zombie Killer",363035031},
    {"Execution Room",1276725389},{"Cleaner Two",2124676438},{"The Ultimate Secret",327192473},
    {"Area 51 Personnel",500837203},{"The Final Blow",2124618952},{"Dominator",2124826516},
    {"The Real Juggernaut",2124510599},{"The Last Hope",2144685313},{"Close Call",2124922469},
    {"Dominant Victory",2126333873},{"Silent Killer",2124509675},{"Tough Resistance",2344943237355141},
    {"Incurable Virus",3842829534117991},{"Faithful Killer",2539279285877606},
    {"Infection Leader",60397418325773},{"It's a trap",2124826515},{"Tiny Destruction",2124826514},
    {"The Curse",2124874450},{"Powerless",2126333889},{"Locked Down",2124606924},
    {"Unstoppable Killers",2144688574},{"Bolt Bait",2124826513},{"Locksmith",2124677672},
    {"50 Rounds",2124446322},{"Kraken K.O.",2124649313},{"Aberration K.O.",2124826517},
    {"Elite Kraken K.O.",2124874448},{"Elite Aberration K.O.",2124874449},
    {"Freed Aliens",2124477582},{"Hawk Eye",2124649311},{"Speed Master",2124505926},
    {"Vicious Quest 1",2129005284},{"Vicious Quest 2",2153181596},
    {"Winter Parkour",2130118669},{"Mr. Icicle's Quest",1268727695703397},
    {"15 minutes",332967435},{"Exclusive Collection",237527591590253},
    {"Exotic Gameplay",2124649312},{"Mysterious Entity",2126897037},
}

local CLASSIC_KILLS = {
    M14=5, R870=10, SVD=15, MP5k=20, M1911=20, ["M16A2/M203"]=25,
    G36C=40, Crossbow=100, AWP=45, M4A1=25, ["AK-47"]=35, AN94=25,
    ["DB Shotgun"]=15, M1014=20, P90=45, ["Colt Anaconda"]=40,
    Flamethrower=35, MG42=50, FreezeGun=20, ["Desert Eagle"]=10, RayGun=30,
}
local JUGGERNAUT_POINTS = {
    M14=50, R870=300, SVD=350, MP5k=450, M1911=400, ["M16A2/M203"]=550,
    G36C=450, Crossbow=150, AWP=300, M4A1=400, ["AK-47"]=500, AN94=500,
    ["DB Shotgun"]=300, M1014=350, P90=550, ["Colt Anaconda"]=150,
    Flamethrower=200, MG42=550, FreezeGun=450, ["Desert Eagle"]=100, RayGun=450,
}
local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 6) end
end

local function getMode(placeId)
    return PLACE_MODES[placeId] or ("Unmapped PlaceId " .. tostring(placeId))
end
local function inspectPackAPunch()
    local services = runtime and runtime.Services
    local world = services and services.Workspace or workspace
    local player = services and services.Players and services.Players.LocalPlayer
    local placeId = game.PlaceId
    local mode = getMode(placeId)
    local machine = world:FindFirstChild("PACKAPUNCH")
    local gui = machine and machine:FindFirstChild("GUI")
    local busy = gui and gui:FindFirstChild("Busy")
    local lines = {
        "Mode: " .. mode,
        "Machine: " .. (machine and "present" or "not found"),
        "GUI: " .. (gui and "present" or "not found"),
        "Busy: " .. (busy and tostring(busy.Value) or "unknown"),
    }
    local replicated = game:GetService("ReplicatedStorage")
    local remoteFolder = replicated:FindFirstChild("Remote Functions")
    local kills, points
    local usesKills = mode == "Classic Mode" or mode == "Hard Classic Mode"
        or mode == "Extreme Classic Mode" or mode == "Killer Mode"
    local usesPoints = mode == "Juggernaut Mode" or mode == "Infection Mode" or mode == "Endless Survival"

    if usesKills then
        local counter = remoteFolder and remoteFolder:FindFirstChild("Get Player Killers Killed")
        if counter and counter:IsA("RemoteFunction") then
            local ok, value = pcall(function() return counter:InvokeServer() end)
            if ok and type(value) == "number" then kills = value end
        end
    elseif usesPoints then
        local counter = remoteFolder and remoteFolder:FindFirstChild("Get Player Points")
        if counter and counter:IsA("RemoteFunction") then
            local ok, value = pcall(function() return counter:InvokeServer() end)
            if ok and type(value) == "number" then points = value end
        end
    end

    local inventoryNames = {}
    local function scanTools(container)
        if not container then return end
        for _, item in ipairs(container:GetChildren()) do
            if item:IsA("Tool") then inventoryNames[item.Name] = true end
        end
    end
    scanTools(player and player:FindFirstChildOfClass("Backpack"))
    scanTools(player and player.Character)

    local requirements, current, unit
    if usesKills then
        requirements, current, unit = CLASSIC_KILLS, kills, "kills"
    elseif mode == "Juggernaut Mode" or mode == "Infection Mode" then
        requirements, current, unit = JUGGERNAUT_POINTS, points, "points"
    end

    if requirements and current then
        table.insert(lines, string.format("Progress: %d %s", current, unit))
        local eligible, locked, upgraded = {}, 0, 0
        for weaponName, requirement in pairs(requirements) do
            if inventoryNames["PAP" .. weaponName] then
                upgraded += 1
            elseif inventoryNames[weaponName] then
                if current >= requirement then
                    eligible[#eligible + 1] = weaponName
                else
                    locked += 1
                end
            end
        end
        table.sort(eligible)
        table.insert(lines, "Owned upgraded weapons: " .. tostring(upgraded))
        table.insert(lines, "Owned but below requirement: " .. tostring(locked))
        table.insert(lines, "Eligible owned weapons: " .. tostring(#eligible))
        if #eligible > 0 then
            table.insert(lines, "Eligible: " .. table.concat(eligible, ", "))
        else
            table.insert(lines, "Eligible: none detected in Backpack/Character")
        end
    elseif mode == "Endless Survival" then
        local power = replicated:FindFirstChild("PowerOn")
        local leaderstats = player and player:FindFirstChild("leaderstats")
        local pointValue = leaderstats and leaderstats:FindFirstChild("Points")
        local costValue = machine and machine:FindFirstChild("Cost")
        local required = costValue and costValue.Value or 5000
        table.insert(lines, "Requirement: PowerOn + machine Cost")
        table.insert(lines, "PowerOn: " .. (power and tostring(power.Value) or "unknown"))
        table.insert(lines, "Points: " .. tostring(points or (pointValue and pointValue.Value) or "unknown"))
        table.insert(lines, "Machine cost: " .. tostring(required))
        table.insert(lines, "Endless uses its own native PAP subclass.")
    elseif usesKills then
        table.insert(lines, "Requirement family: kill count; counter query unavailable")
    elseif usesPoints then
        table.insert(lines, "Requirement family: points; counter query unavailable")
    else
        table.insert(lines, "Requirement family: not verified for this mode")
    end

    table.insert(lines, "Only owned tools are evaluated; eligibility is an estimate.")
    table.insert(lines, "Use the game's native PAP UI to perform the upgrade.")
    notify("Pack-a-Punch Status", table.concat(lines, "\n"), "Info")
end
local function inspectRoundAndRoles()
    local services = runtime and runtime.Services
    local players = services and services.Players or game:GetService("Players")
    local world = services and services.Workspace or workspace
    local replicated = game:GetService("ReplicatedStorage")
    local player = players.LocalPlayer
    local mode = getMode(game.PlaceId)
    local lines = { "Mode: " .. mode }

    if mode == "Juggernaut Mode" then
        local playing = replicated:FindFirstChild("Playing")
        local timeLeft = replicated:FindFirstChild("TimeLeft")
        local intermission = replicated:FindFirstChild("Intermission")
        local minPlayers = replicated:FindFirstChild("MinPlayers")
        local killers = world:FindFirstChild("Killers")
        local activeCount, spectatorCount = 0, 0
        local targets = {}
        for _, candidate in ipairs(players:GetPlayers()) do
            local character = candidate.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local participation = character and character:FindFirstChild("Playing")
            local isPlaying = participation and participation:IsA("BoolValue") and participation.Value == true
            local isKiller = killers and character and character:IsDescendantOf(killers)
            if isPlaying and not isKiller and humanoid and humanoid.Health > 0 then
                activeCount += 1
                targets[#targets + 1] = candidate.Name
            end
            if candidate == player and character then
                table.insert(lines, "Your Playing flag: " .. tostring(isPlaying == true))
                table.insert(lines, "Your character is Killer: " .. tostring(isKiller == true))
                table.insert(lines, "Your Humanoid alive: " .. tostring(humanoid ~= nil and humanoid.Health > 0))
            end
        end
        local localCharacter = player and player.Character
        local localPlaying = localCharacter and localCharacter:FindFirstChild("Playing")
        local localKiller = killers and localCharacter and localCharacter:IsDescendantOf(killers)
        local localCanSpectate = playing and playing.Value == true
            and localPlaying and localPlaying:IsA("BoolValue") and localPlaying.Value == false
            and not localKiller
        if localCanSpectate then
            spectatorCount = #targets
        end
        table.insert(lines, "Round active: " .. tostring(playing and playing.Value or false))
        local intermissionValue = intermission and intermission.Value
        local timeValue = timeLeft and timeLeft.Value
        local minimumValue = minPlayers and minPlayers.Value
        table.insert(lines, "Intermission: " .. tostring(intermission and intermissionValue or false))
        table.insert(lines, "Time left: " .. (timeLeft and tostring(timeValue) or "unknown"))
        table.insert(lines, "Minimum players: " .. (minPlayers and tostring(minimumValue) or "unknown"))
        table.insert(lines, "Living participating non-killers: " .. tostring(activeCount))
        table.insert(lines, "Native spectator eligibility: " .. tostring(localCanSpectate == true))
        table.insert(lines, "Native spectator targets: " .. tostring(localCanSpectate and spectatorCount or 0))
        table.insert(lines, "Spectator camera is not modified.")
    elseif mode == "Infection Mode" then
        local teams = game:GetService("Teams")
        local survivors = teams:FindFirstChild("Survivors")
        local infected = teams:FindFirstChild("Infected")
        table.insert(lines, "Local team: " .. tostring(player and player.Team and player.Team.Name or "none"))
        table.insert(lines, "Survivors: " .. tostring(survivors and #survivors:GetPlayers() or "team unavailable"))
        table.insert(lines, "Infected: " .. tostring(infected and #infected:GetPlayers() or "team unavailable"))
        local killers = world:FindFirstChild("Killers")
        local character = player and player.Character
        table.insert(lines, "Local character under Killers: " .. tostring(killers ~= nil and character ~= nil and character:IsDescendantOf(killers)))
        table.insert(lines, "Role assignment and conversion remain server-authoritative.")
    elseif mode == "Killer Mode" then
        local teams = game:GetService("Teams")
        local survivors = teams:FindFirstChild("Survivors")
        local killersTeam = teams:FindFirstChild("Killers")
        local killerFolder = world:FindFirstChild("Killers")
        local targetsFolder = world:FindFirstChild("Characters to kill")
        local function countLiving(folder)
            local count = 0
            if not folder then return count end
            for _, item in ipairs(folder:GetChildren()) do
                if item:IsA("Model") then
                    local humanoid = item:FindFirstChildOfClass("Humanoid")
                    if humanoid and humanoid.Health > 0 then count += 1 end
                end
            end
            return count
        end
        local character = player and player.Character
        local localIsKiller = killerFolder and character and character:IsDescendantOf(killerFolder) or false
        table.insert(lines, "Local team: " .. tostring(player and player.Team and player.Team.Name or "none"))
        table.insert(lines, "Local character under Workspace.Killers: " .. tostring(localIsKiller))
        table.insert(lines, "Survivor team members: " .. tostring(survivors and #survivors:GetPlayers() or "team unavailable"))
        table.insert(lines, "Killer team members: " .. tostring(killersTeam and #killersTeam:GetPlayers() or "team unavailable"))
        table.insert(lines, "Living Workspace.Killers models: " .. tostring(countLiving(killerFolder)))
        table.insert(lines, "Living Characters to kill models: " .. tostring(countLiving(targetsFolder)))
        table.insert(lines, "Damage, ability use, and role assignment remain server-authoritative.")
    else
        table.insert(lines, "Round and role details are available only in Juggernaut, Infection, and Killer Mode.")
    end

    notify("Role Status", table.concat(lines, "\n"), "Info")
end
local function checkBadges()
    local player = runtime and runtime.Services and runtime.Services.Players.LocalPlayer
    local replicated = runtime and runtime.Services and runtime.Services.ReplicatedStorage
    if not player or not replicated then
        notify("Badge Collection", "Player or ReplicatedStorage is unavailable", "Warning")
        return
    end
    local folder = replicated:FindFirstChild("Remote Functions")
    local remote = folder and folder:FindFirstChild("UserHasBadge")
    if not remote or not remote:IsA("RemoteFunction") then
        notify("Badge Collection", "The game's UserHasBadge RemoteFunction is unavailable in this place", "Warning")
        return
    end
    task.spawn(function()
        local owned, unknown = {}, {}
        for index, badge in ipairs(BADGES) do
            local ok, result = pcall(function() return remote:InvokeServer(badge[2]) end)
            if ok and result == true then
                owned[#owned + 1] = badge[1]
            elseif not ok then
                unknown[#unknown + 1] = badge[1]
            end
            if index % 4 == 0 then task.wait(0.35) end
        end
        local message = string.format("Ownership checks: %d/%d\nOwned: %d\nUnresolved checks: %d\n\n", #BADGES - #unknown, #BADGES, #owned, #unknown)
        if #owned > 0 then message = message .. "Owned badges:\n• " .. table.concat(owned, "\n• ") end
        if #unknown > 0 then message = message .. "\n\nCould not verify:\n• " .. table.concat(unknown, "\n• ") end
        message = message .. "\n\nThis checks ownership only. It does not award badges or fake progress."
        notify("Badge Collection", message, "Info")
    end)
end
local function inspectArea51PersonnelProgress()
    local services = runtime and runtime.Services
    local players = services and services.Players or game:GetService("Players")
    local player = players.LocalPlayer
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local secrets = backpack and backpack:FindFirstChild("Secrets")
    if not secrets then
        notify("Personnel Progress", "Backpack.Secrets is not available in this place/session. Join Classic Mode and inspect again after the game provisions the checklist.", "Warning")
        return
    end

    local completed, incomplete, unknown = {}, {}, {}
    local observed = 0
    for _, item in ipairs(secrets:GetChildren()) do
        if item:IsA("BoolValue") then
            observed += 1
            if item.Value == true then
                completed[#completed + 1] = item.Name
            else
                incomplete[#incomplete + 1] = item.Name
            end
        else
            unknown[#unknown + 1] = item.Name .. " (" .. item.ClassName .. ")"
        end
    end
    table.sort(completed)
    table.sort(incomplete)
    table.sort(unknown)

    local lines = {
        "Live replicated checklist snapshot",
        string.format("Completed: %d / %d BoolValues", #completed, observed),
        string.format("Remaining: %d", #incomplete),
        "Checklist children are counted dynamically; no fixed total is assumed.",
        "",
    }
    if #incomplete > 0 then
        table.insert(lines, "REMAINING:")
        for _, name in ipairs(incomplete) do table.insert(lines, "• " .. name) end
    else
        table.insert(lines, "All currently provisioned BoolValues read true.")
    end
    if #completed > 0 then
        table.insert(lines, "")
        table.insert(lines, "COMPLETED:")
        for _, name in ipairs(completed) do table.insert(lines, "• " .. name) end
    end
    if #unknown > 0 then
        table.insert(lines, "")
        table.insert(lines, "NON-BoolValue children:")
        for _, name in ipairs(unknown) do table.insert(lines, "• " .. name) end
    end
    table.insert(lines, "")
    table.insert(lines, "Source note: the client checklist listens to these replicated values. The server-side task producers and badge-award handler were filtered from the supplied export.")
    table.insert(lines, "This status view only reads current values. It does not set flags, trigger interactions, teleport, or award badges.")
    notify("Personnel Progress", table.concat(lines, "\n"), "Info")
end

local function init(env)
    runtime = env.Jkrouzt
end

return {
    { Name = "SATKIAPackAPunchInspector", Description = "Shows machine availability, native requirement progress, and eligible owned weapons.", Category = "SATKIA", Type = "Feature", UI = { Control = "Button", Label = "PACK-A-PUNCH STATUS", Width = 190, OnClick = inspectPackAPunch }, Init = init },
    { Name = "SATKIARoundRoleInspector", Description = "Shows current round and player-role status for supported modes.", Category = "SATKIA", Type = "Feature", UI = { Control = "Button", Label = "ROLE STATUS", Width = 190, OnClick = inspectRoundAndRoles }, Init = init },
    { Name = "SATKIAArea51PersonnelProgress", Description = "Shows completed and remaining live Personnel checklist entries.", Category = "SATKIA", Type = "Feature", UI = { Control = "Button", Label = "PERSONNEL PROGRESS", Width = 210, OnClick = inspectArea51PersonnelProgress }, Init = init },
    { Name = "SATKIABadgeAchiever", Description = "Checks ownership of the source-catalogued badges through the game's existing read-only query.", Category = "SATKIA", Type = "Feature", UI = { Control = "Button", Label = "CHECK BADGE COLLECTION", Width = 190, OnClick = checkBadges }, Init = init },
}
