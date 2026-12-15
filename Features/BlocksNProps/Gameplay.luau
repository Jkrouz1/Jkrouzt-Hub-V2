-- Blocks n' Props: role-aware objective assistance and local team visibility.
local runtime
local function notify(text, level)
    if runtime and runtime.UI then runtime.UI:Notify("Blocks n' Props", text, level or "Info", 4) end
end
local function currentRole()
    local player=runtime and runtime.Services.Players.LocalPlayer
    local team=player and player.Team
    return team and team.Name or "Unassigned"
end
local function characterRoot()
    local player=runtime and runtime.Services.Players.LocalPlayer
    local character=player and player.Character
    local humanoid=character and character:FindFirstChildOfClass("Humanoid")
    local root=character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or humanoid.Health<=0 or not root then return nil end
    return character,root
end
local function towerButton()
    local workspace=runtime and runtime.Services.Workspace
    local map=workspace and workspace:FindFirstChild("Map")
    local classic=map and map:FindFirstChild("Classic")
    local button=classic and classic:FindFirstChild("Button")
    return button and button:IsA("BasePart") and button or nil
end
local function goToObjective(silent)
    local role=currentRole()
    if role~="Towers" then
        if not silent then notify("Current role: "..role..". The source's auto-finish route applies only to the Towers team; no self-elimination shortcut is used.","Warning") end
        return
    end
    local character,root=characterRoot(); local button=towerButton()
    if not character or not button then if not silent then notify("Tower objective or living character unavailable","Warning") end; return end
    local ok,err=pcall(function() character:PivotTo(button.CFrame+Vector3.new(0,3,0)) end)
    if not silent then notify(ok and "Moved to the Tower objective locally; server acceptance is unverified" or tostring(err),ok and "Success" or "Warning") end
end
local function roleStatus()
    local role=currentRole()
    local button=towerButton()
    notify("Current team: "..role.." | Tower objective: "..(button and "available" or "not found"))
end
local function killBrickAssist(env)
    local workspace=runtime.Services.Workspace
    local map=workspace:FindFirstChild("Map")
    local classic=map and map:FindFirstChild("Classic")
    local brick=classic and classic:FindFirstChild("KillBrick")
    if not brick then notify("Classic KillBrick not found","Warning"); return end
    local saved={}
    local function apply(part)
        if part:IsA("BasePart") then
            if saved[part]==nil then saved[part]={CanTouch=part.CanTouch,CanCollide=part.CanCollide} end
            part.CanTouch=false
        end
    end
    if brick:IsA("BasePart") then apply(brick) end
    for _,obj in ipairs(brick:GetDescendants()) do apply(obj) end
    env.Scope:OnCleanup(function()
        for part,values in pairs(saved) do if part.Parent then pcall(function() part.CanTouch=values.CanTouch; part.CanCollide=values.CanCollide end) end end
    end)
    notify("KillBrick touch disabled locally; original state will be restored on disable")
end
local function teamHighlight(env)
    local players=runtime.Services.Players
    local localPlayer=players.LocalPlayer
    local highlights={}
    local function clear(player)
        local h=highlights[player]
        if h then pcall(function() h:Destroy() end); highlights[player]=nil end
    end
    local function update(player)
        if player==localPlayer then return end
        local char=player.Character
        if not char then clear(player); return end
        local role=localPlayer.Team and localPlayer.Team.Name
        local targetTeam=role=="Towers" and "Destroyer" or "Towers"
        if player.Team and player.Team.Name==targetTeam then
            local h=highlights[player]
            if not h or h.Parent~=char then clear(player); h=Instance.new("Highlight"); h.Name="JkrouztBNPTeamHighlight"; h.Adornee=char; h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop; h.FillTransparency=0.72; h.OutlineTransparency=0; h.Parent=char; highlights[player]=h end
        else clear(player) end
    end
    for _,player in ipairs(players:GetPlayers()) do update(player) end
    env.Scope:Connect(players.PlayerAdded,function(player) env.Scope:Connect(player.CharacterAdded,function() task.wait(0.25); update(player) end); update(player) end)
    for _,player in ipairs(players:GetPlayers()) do env.Scope:Connect(player.CharacterAdded,function() task.wait(0.25); update(player) end) end
    env.Scope:Connect(players.PlayerRemoving,clear)
    env.Scope:Connect(localPlayer:GetPropertyChangedSignal("Team"),function() for _,player in ipairs(players:GetPlayers()) do update(player) end end)
    env.Scope:OnCleanup(function() for player in pairs(highlights) do clear(player) end end)
end
return {
    {
        Name="BlocksNPropsRoleStatus",Description="Shows the local role and detects the Classic map's Tower objective",Category="Blocks n' Props",Type="Feature",DefaultState=false,
        UI={Control="Group",Title="Round & Objective",Collapsible=true,Collapsed=false,Gap=5,Width=235,Controls={
            {Caption="Role status",Control="Button",Label="CHECK ROLE",Width=120,OnClick=roleStatus},
            {Caption="Tower objective",Control="Button",Label="GO TO TOWER BUTTON",Width=160,OnClick=goToObjective},
        }},Init=function(env) runtime=env.Jkrouzt end,
    },
    {
        Name="BlocksNPropsTeamESP",Description="Highlights the opposing team locally; adapts to Towers or Destroyer role",Category="Blocks n' Props",Type="Feature",DefaultState=false,UI={Control="Toggle"},
        Init=function(env) runtime=env.Jkrouzt end,Start=teamHighlight,
    },
    {
        Name="BlocksNPropsKillBrickAssist",Description="Disables the Classic map KillBrick touch locally and restores its original state on disable",Category="Blocks n' Props",Type="Feature",DefaultState=false,UI={Control="Toggle"},
        Init=function(env) runtime=env.Jkrouzt end,Start=killBrickAssist,
    },
    {
        Name="BlocksNPropsAutoFinish",Description="Preserves the reference Auto-finish role loop: Towers repeatedly reach the button; Destroyer self-resets to cycle its own character without deleting body parts",Category="Blocks n' Props",Type="Feature",DefaultState=false,UI={Control="Toggle"},
        Init=function(env) runtime=env.Jkrouzt end,
        Start=function(env)
            local player=runtime.Services.Players.LocalPlayer
            env.Scope:Spawn(function()
                while true do
                    local role=currentRole()
                    if role=="Towers" then
                        goToObjective(true)
                        task.wait(0.5)
                    elseif role=="Destroyer" then
                        local char=player.Character
                        local humanoid=char and char:FindFirstChildOfClass("Humanoid")
                        local root=char and char:FindFirstChild("HumanoidRootPart")
                        if humanoid and humanoid.Health>0 then
                            pcall(function() humanoid.Health=0 end)
                            task.wait(0.3)
                            if humanoid.Parent and humanoid.Health>0 and root then
                                pcall(function() root.CFrame=CFrame.new(0,-1000000,0) end)
                            end
                        else
                            task.wait(0.5)
                        end
                        task.wait(0.7)
                    else
                        task.wait(0.75)
                    end
                end
            end)
        end,
    },
}
