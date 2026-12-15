-- SATKIA Mode Status
-- Mode-aware state detection and reporting for Lobby, Classic, Juggernaut,
-- Killer Mode and Infection. This module builds a concise mode status summary from observed state;
-- it does not force role changes, join matches, invoke remotes, or automate combat.
local runtime

local PLACE = {
    [155382109] = "Lobby",
    [2092166489] = "Classic",
    [5740483929] = "Hard Classic",
    [3182083477] = "Extreme Classic",
    [4678052190] = "Juggernaut",
    [2092167559] = "Killer Mode",
    [1076129670] = "Infection",
}

local function notify(title, message, level)
    if runtime and runtime.UI then runtime.UI:Notify(title, message, level or "Info", 8) end
end

local function services()
    local s = runtime and runtime.Services
    local players = s and s.Players
    local player = players and players.LocalPlayer
    return s, players, player
end

local function valueAt(root, name)
    local obj = root and root:FindFirstChild(name)
    if obj and (obj:IsA("BoolValue") or obj:IsA("IntValue") or obj:IsA("NumberValue") or obj:IsA("StringValue")) then
        return tostring(obj.Value)
    end
    return obj and obj.ClassName or "not replicated"
end

local function countChildren(folder)
    if not folder then return 0 end
    local n = 0
    for _, child in ipairs(folder:GetChildren()) do n += 1 end
    return n
end

local function personnelCounts(player)
    local backpack = player and player:FindFirstChildOfClass("Backpack")
    local secrets = backpack and backpack:FindFirstChild("Secrets")
    local total, done = 0, 0
    if secrets then
        for _, item in ipairs(secrets:GetChildren()) do
            if item:IsA("BoolValue") then
                total += 1
                if item.Value then done += 1 end
            end
        end
    end
    return done, total
end

local function lobbySnapshot(player, players)
    local replicated = game:GetService("ReplicatedStorage")
    local gui = player and player:FindFirstChildOfClass("PlayerGui")
    local labels, modeHints = 0, {}
    if gui then
        for _, obj in ipairs(gui:GetDescendants()) do
            if obj:IsA("TextLabel") or obj:IsA("TextButton") then
                labels += 1
                local t = string.lower(obj.Text or "")
                for _, keyword in ipairs({"classic", "juggernaut", "infection", "killer", "hard", "extreme"}) do
                    if string.find(t, keyword, 1, true) then modeHints[keyword] = true end
                end
            end
        end
    end
    local hints = {}
    for name in pairs(modeHints) do table.insert(hints, name) end
    table.sort(hints)
    return {
        "Profile: Main Menu / Lobby",
        "Players in lobby: " .. tostring(players and #players:GetPlayers() or 0),
        "Visible UI text controls: " .. labels,
        "Mode names visible in UI: " .. (#hints > 0 and table.concat(hints, ", ") or "none detected"),
        "Constants module: " .. (replicated:FindFirstChild("Constants") and "present" or "not found"),
        "TeleportEvents: " .. (replicated:FindFirstChild("TeleportEvents") and "present" or "not found"),
        "Automation: observes lobby state only; selection and matchmaking remain native UI actions.",
    }
end

local function classicSnapshot(player, mode)
    local area = workspace:FindFirstChild("AREA51")
    local pap = workspace:FindFirstChild("PACKAPUNCH")
    local killers = workspace:FindFirstChild("Killers")
    local targets = workspace:FindFirstChild("Characters to kill")
    local done, total = personnelCounts(player)
    local weaponCount = countChildren(workspace:FindFirstChild("Weapons"))
    return {
        "Profile: " .. mode,
        "AREA51: " .. (area and "present" or "not found"),
        "Killer models: " .. countChildren(killers),
        "Target models: " .. countChildren(targets),
        "World weapon entries: " .. weaponCount,
        "Personnel checklist: " .. done .. "/" .. total .. (total == 0 and " (not replicated)" or ""),
        "Pack-a-Punch machine: " .. (pap and "present" or "not found"),
        "Automation: Classic objective/resource workflows available when their source-backed targets exist.",
    }
end

local function juggernautSnapshot(player, players)
    local replicated = game:GetService("ReplicatedStorage")
    local playing = valueAt(replicated, "Playing")
    local timeLeft = valueAt(replicated, "TimeLeft")
    local intermission = valueAt(replicated, "Intermission")
    local minPlayers = valueAt(replicated, "MinPlayers")
    local killers = workspace:FindFirstChild("Killers")
    local team = player and player.Team and player.Team.Name or "none"
    local charPlaying = player and player.Character and player.Character:FindFirstChild("Playing")
    local localParticipation = charPlaying and charPlaying:IsA("BoolValue") and tostring(charPlaying.Value) or "not replicated"
    return {
        "Profile: Juggernaut",
        "Local team: " .. team,
        "Character Playing flag: " .. localParticipation,
        "Replicated Playing: " .. playing,
        "TimeLeft: " .. timeLeft,
        "Intermission: " .. intermission,
        "MinPlayers: " .. minPlayers,
        "Killer models: " .. countChildren(killers),
        "Players: " .. tostring(players and #players:GetPlayers() or 0),
        "Automation: role and round aware; spectator/participant state is read-only.",
    }
end

local function killerSnapshot(player, players)
    local killers = workspace:FindFirstChild("Killers")
    local targets = workspace:FindFirstChild("Characters to kill")
    local character = player and player.Character
    local localInKillers = character and killers and character:IsAncestorOf(character) or false
    return {
        "Profile: Killer Mode",
        "Local team: " .. (player and player.Team and player.Team.Name or "none"),
        "Local character under Workspace.Killers: " .. tostring(localInKillers),
        "Killer models: " .. countChildren(killers),
        "Target models: " .. countChildren(targets),
        "Players: " .. tostring(players and #players:GetPlayers() or 0),
        "Automation: tracks role/world presentation; no automated attacks or damage manipulation.",
    }
end

local function infectionSnapshot(player, players)
    local teams = game:GetService("Teams")
    local lines = {"Profile: Infection", "Local team: " .. (player and player.Team and player.Team.Name or "none")}
    for _, teamName in ipairs({"Survivors", "Infected"}) do
        local team = teams:FindFirstChild(teamName)
        local n = 0
        if team and players then
            for _, p in ipairs(players:GetPlayers()) do if p.Team == team then n += 1 end end
        end
        table.insert(lines, teamName .. " players: " .. n .. (team and "" or " (team unavailable)"))
    end
    table.insert(lines, "Killer/infected models: " .. countChildren(workspace:FindFirstChild("Killers")))
    table.insert(lines, "Automation: team-aware role tracking and resource support; conversion is server controlled.")
    return lines
end

local function snapshot()
    local _, players, player = services()
    local mode = PLACE[game.PlaceId] or "Unsupported place"
    local lines
    if mode == "Lobby" then lines = lobbySnapshot(player, players)
    elseif mode == "Juggernaut" then lines = juggernautSnapshot(player, players)
    elseif mode == "Killer Mode" then lines = killerSnapshot(player, players)
    elseif mode == "Infection" then lines = infectionSnapshot(player, players)
    elseif string.find(mode, "Classic", 1, true) then lines = classicSnapshot(player, mode)
    else lines = {"Unsupported SATKIA place: " .. tostring(game.PlaceId), "No mode-specific automation is registered."} end

    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local healthBand = "no character"
    if humanoid then
        local ratio = humanoid.Health / math.max(1, humanoid.MaxHealth)
        healthBand = ratio <= 0.2 and "critical" or (ratio <= 0.4 and "low" or (ratio <= 0.7 and "wounded" or "healthy"))
    end
    local teamName = player and player.Team and player.Team.Name or "none"
    local replicated = game:GetService("ReplicatedStorage")
    local intermission = valueAt(replicated, "Intermission")
    local playing = valueAt(replicated, "Playing")
    local killerCount = countChildren(workspace:FindFirstChild("Killers"))
    local targetCount = countChildren(workspace:FindFirstChild("Characters to kill"))
    local objectiveDone, objectiveTotal = personnelCounts(player)
    local survivors, infected = 0, 0
    local teams = game:GetService("Teams")
    local survivorsTeam, infectedTeam = teams:FindFirstChild("Survivors"), teams:FindFirstChild("Infected")
    local _, players = services()
    if players then
        for _, other in ipairs(players:GetPlayers()) do
            if survivorsTeam and other.Team == survivorsTeam then survivors += 1 end
            if infectedTeam and other.Team == infectedTeam then infected += 1 end
        end
    end
    -- Deliberately exclude TimeLeft: its countdown changes every second and would
    -- turn the monitor into notification spam instead of detecting state transitions.
    local fingerprint = table.concat({mode, teamName, healthBand, intermission, playing,
        tostring(killerCount), tostring(targetCount), tostring(objectiveDone), tostring(objectiveTotal),
        tostring(survivors), tostring(infected)}, "|")
    return mode, lines, fingerprint
end

local function report()
    local mode, lines = snapshot()
    notify("Mode Status · " .. mode, table.concat(lines, "\n"), "Info")
end

local function init(env)
    runtime = env.Jkrouzt
end

return {
    {
        Name = "SATKIAModeAutomationReport",
        Description = "Builds a place-specific status report for Lobby, Classic difficulties, Juggernaut, Killer Mode, or Infection using only replicated client state.",
        Category = "SATKIA",
        Type = "Feature",
        UI = { Control = "Button", Label = "MODE STATUS", Width = 210, OnClick = report },
        Init = init,
    },
}
