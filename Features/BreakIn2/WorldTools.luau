-- Break In 2: world shortcuts and reversible local-only scene controls.
local runtime
local function notify(text,level) if runtime and runtime.UI then runtime.UI:Notify("Break In 2",text,level or "Info",4) end end
local function services() return runtime and runtime.Services end
local function moveToPart(part)
    local s=services(); local player=s and s.Players.LocalPlayer; local char=player and player.Character
    local root=char and char:FindFirstChild("HumanoidRootPart"); local hum=char and char:FindFirstChildOfClass("Humanoid")
    if not (root and hum and hum.Health>0 and part and part:IsA("BasePart")) then notify("Destination or living character unavailable","Warning"); return end
    local ok,err=pcall(function() char:PivotTo(part.CFrame+Vector3.new(0,3,0)) end)
    notify(ok and "Local destination move requested" or tostring(err),ok and "Success" or "Warning")
end
local function findPart(path)
    local current=services() and services().Workspace
    for name in string.gmatch(path,"[^/]+") do current=current and current:FindFirstChild(name) end
    if current and current:IsA("BasePart") then return current end
    return current and current:FindFirstChildWhichIsA("BasePart",true)
end
local function localSuppress(env,mode)
    local s=services(); local world=s and s.Workspace
    if not world then error("Workspace unavailable",0) end
    local saved=setmetatable({}, {__mode="k"})
    local function hide(part)
        if not part:IsA("BasePart") or saved[part] then return end
        saved[part]={LocalTransparencyModifier=part.LocalTransparencyModifier,CanTouch=part.CanTouch,CanCollide=part.CanCollide}
        pcall(function() part.LocalTransparencyModifier=1; part.CanTouch=false end)
    end
    local player=services().Players.LocalPlayer
    local function hideTree(obj)
        if obj:IsA("BasePart") then hide(obj) end
        for _,d in ipairs(obj:GetDescendants()) do if d:IsA("BasePart") then hide(d) end end
    end
    local function consider(obj)
        if mode=="NPC" then
            if obj:IsA("Model") and (obj.Name:match("BadGuy") or obj.Name:match("Villain") or obj.Name:match("Brute")) then hideTree(obj) end
        elseif mode=="Props" then
            local names={Tredmills=true,Treadmills=true,BenchPresses=true,Projector=true,VendingMachines=true}
            if names[obj.Name] then hideTree(obj) end
        elseif mode=="House" then
            local house=world:FindFirstChild("TheHouse")
            if house and obj:IsDescendantOf(house) and obj.Name~="FloorLayer" and not obj:FindFirstAncestor("FloorLayer") then
                if obj:IsA("BasePart") then hide(obj) end
            end
        elseif mode=="Scene" then
            if obj:IsA("BasePart") and not (player.Character and obj:IsDescendantOf(player.Character)) then hide(obj) end
        end
    end
    for _,obj in ipairs(world:GetDescendants()) do consider(obj) end
    env.Scope:Connect(world.DescendantAdded,function(obj) task.defer(function() if obj.Parent then consider(obj) end end) end)
    if mode=="Players" then
        local function applyPlayer(target)
            if target==player then return end
            local function applyCharacter(char) hideTree(char) end
            if target.Character then applyCharacter(target.Character) end
            env.Scope:Connect(target.CharacterAdded,applyCharacter)
        end
        for _,target in ipairs(services().Players:GetPlayers()) do applyPlayer(target) end
        env.Scope:Connect(services().Players.PlayerAdded,applyPlayer)
    end
    env.Scope:OnCleanup(function()
        for part,old in pairs(saved) do if part.Parent then pcall(function() for key,value in pairs(old) do part[key]=value end end) end end
        table.clear(saved)
    end)
    local messages={NPC="Hostile NPCs hidden locally",Props="Selected world props hidden locally",House="House geometry hidden locally",Scene="World geometry hidden locally",Players="Other player avatars hidden locally"}
    notify((messages[mode] or "Local scene filter enabled").."; original visibility restores on disable")
end
local dynamic={
    {"Experiment Room","Final/Factory/RedDesk/Drawer"},
    {"Cafeteria","Final/Factory"},
    {"Rainbow Pizza Box","RainbowPizzaBox"},
}
local controls={}
for _,entry in ipairs(dynamic) do
    local label,path=entry[1],entry[2]
    controls[#controls+1]={Caption=label,Control="Button",Label="GO · "..label,Width=155,OnClick=function() local part=findPart(path); if not part then notify(label.." destination unavailable","Warning") else moveToPart(part) end end}
end
return {
    {Name="BreakIn2DynamicNavigation",Description="Dynamic shortcuts for source-referenced rooms and objects",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Group",Title="Additional Locations",Collapsible=true,Collapsed=true,Gap=5,Width=245,Controls=controls},Init=function(env) runtime=env.Jkrouzt end},
    {Name="BreakIn2LocalHideHostiles",Description="Hides hostile NPC models locally and restores original part visibility when disabled",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) localSuppress(env,"NPC") end},
    {Name="BreakIn2LocalHideWorldProps",Description="Hides source-listed clutter props locally and restores them when disabled",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) localSuppress(env,"Props") end},
    {Name="BreakIn2LocalHideHouse",Description="Local-only equivalent of removing the house; FloorLayer is preserved and all changes restore on disable",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) localSuppress(env,"House") end},
    {Name="BreakIn2LocalHideScene",Description="Local-only scene suppression equivalent to clearing the world view; local character is preserved and changes restore on disable",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) localSuppress(env,"Scene") end},
    {Name="BreakIn2LocalHideOtherPlayers",Description="Hides other player avatars only on this client and restores them on disable; does not alter other players",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) localSuppress(env,"Players") end},
}
