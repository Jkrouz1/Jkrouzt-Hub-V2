-- Break In 2: source-derived interactions and local quality-of-life controls.
local runtime
local function notify(text, level)
    if runtime and runtime.UI then runtime.UI:Notify("Break In 2", text, level or "Info", 4) end
end
local function services() return runtime and runtime.Services end
local function event(name)
    local s=services(); local rs=s and s.ReplicatedStorage
    local folder=rs and rs:FindFirstChild("Events")
    local obj=folder and folder:FindFirstChild(name)
    if obj and obj:IsA("RemoteEvent") then return obj end
    notify("Events."..name.." unavailable", "Warning"); return nil
end
local function fire(name, ...)
    local obj=event(name); if not obj then return false end
    local args=table.pack(...)
    local ok,err=pcall(function() obj:FireServer(table.unpack(args,1,args.n)) end)
    notify(ok and (name.." request sent; server acceptance unverified") or tostring(err), ok and "Success" or "Warning")
    return ok
end
local function moveTo(position)
    local s=services(); local player=s and s.Players.LocalPlayer; local character=player and player.Character
    local humanoid=character and character:FindFirstChildOfClass("Humanoid"); local root=character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or humanoid.Health<=0 or not root then notify("Living character unavailable", "Warning"); return end
    local ok,err=pcall(function() character:PivotTo(CFrame.new(position) * (root.CFrame-root.Position)) end)
    notify(ok and "Local movement requested; server correction is possible" or tostring(err), ok and "Success" or "Warning")
end
local function give(name)
    if name=="Armor" then return fire("Vending",3,"Armor2","Armor",tostring(services().Players.LocalPlayer),1) end
    if name=="Bat" or name=="Hammer" or name=="Wrench" or name=="Broom" or name=="Pitchfork" or name=="Crowbar1" or name=="Crowbar2" then
        return fire("Vending",3,name,"Weapons",services().Players.LocalPlayer.Name,1)
    end
    return fire("GiveTool", name)
end
local function equipTool(player, toolName)
    local backpack=player and player:FindFirstChildOfClass("Backpack")
    local character=player and player.Character
    local tool=(backpack and backpack:FindFirstChild(toolName)) or (character and character:FindFirstChild(toolName))
    if not tool then return false end
    if character then tool.Parent=character end
    return true
end
local function getDog()
    local s=services(); local player=s and s.Players.LocalPlayer
    local gui=player and player:FindFirstChildOfClass("PlayerGui")
    local assets=gui and gui:FindFirstChild("Assets")
    local note=assets and assets:FindFirstChild("Note")
    note=note and note:FindFirstChild("Note")
    note=note and note:FindFirstChild("Note")
    if not note then notify("Twando food preference UI unavailable","Warning"); return end
    local sent=0
    for _,circle in ipairs(note:GetChildren()) do
        if circle.Name:match("Circle") and circle.Visible then
            local item=circle.Name:gsub("Circle","")
            give(item); task.wait(0.15)
            if equipTool(player,item) then
                moveTo(Vector3.new(-257.57,29.45,-910.45))
                local cat=event("CatFed")
                if cat then pcall(function() cat:FireServer(item) end); sent+=1 end
            end
        end
    end
    notify("Twando interaction requests sent: "..sent.."; verify the badge/game response")
end
local function getAgent()
    local player=services().Players.LocalPlayer
    give("Louise"); task.wait(0.2)
    if not equipTool(player,"Louise") then notify("Louise tool was not granted","Warning"); return end
    fire("LouiseGive",2)
end
local function getUncle()
    local player=services().Players.LocalPlayer
    give("Key"); task.wait(0.2)
    if not equipTool(player,"Key") then notify("Key tool was not granted","Warning"); return end
    fire("KeyEvent")
end
local destinations={
    {"Boss Fight",Vector3.new(-1565.79,-368.71,-1040.67)}, {"Shop",Vector3.new(-246.65,30.45,-847.32)}, {"Kitchen",Vector3.new(-249.75,30.45,-732.70)},
    {"Fighting Arena",Vector3.new(-255.52,62.71,-723.44)}, {"Gym",Vector3.new(-256.48,63.45,-840.83)},
    {"Feeding Instructions",Vector3.new(-207.89,60.45,-830.58)}, {"Scary Mary Pillar",Vector3.new(-1501.50,-325.16,-1060.63)},
    {"Golden Apple",Vector3.new(61.88,29.45,-534.38)}, {"Middle Room",Vector3.new(-209.95,30.46,-789.72)},
    {"Outside Loot",Vector3.new(-199.24,30,-790.18)}, {"Agent Bradley",Vector3.new(-281.79,95.45,-790.56)},
    {"Twando",Vector3.new(-257.57,29.45,-910.45)}, {"Uncle Pete",Vector3.new(-294.21,63.42,-737.71)},
    {"Golden Crowbar",Vector3.new(-147.34,29.45,-929.37)}, {"Purple Mask",Vector3.new(102.56,29.25,-976.39)},
}
local navControls={}
for _,entry in ipairs(destinations) do local label,pos=entry[1],entry[2]; navControls[#navControls+1]={Caption=label,Control="Button",Label="GO · "..label,Width=125,OnClick=function() moveTo(pos) end} end
local function getBestTool()
    local player=services() and services().Players.LocalPlayer
    local gui=player and player:FindFirstChildOfClass("PlayerGui")
    local assets=gui and gui:FindFirstChild("Assets")
    local note=assets and assets:FindFirstChild("Note")
    note=note and note:FindFirstChild("Note")
    note=note and note:FindFirstChild("Note")
    if not note then notify("Best-weapon note UI unavailable","Warning"); return end
    local count=0
    for _,circle in ipairs(note:GetChildren()) do
        if circle.Name:match("Circle") and circle.Visible then
            give(circle.Name:gsub("Circle","")); count+=1
        end
    end
    notify("Requested "..count.." currently highlighted weapon(s); server validation applies")
end
local function equipAllTools(equip)
    local player=services() and services().Players.LocalPlayer
    local character=player and player.Character
    local backpack=player and player:FindFirstChildOfClass("Backpack")
    if not (character and backpack) then notify("Character or Backpack unavailable","Warning"); return end
    local count=0
    if equip then
        for _,tool in ipairs(backpack:GetChildren()) do if tool:IsA("Tool") then tool.Parent=character; count+=1 end end
    else
        for _,tool in ipairs(character:GetChildren()) do if tool:IsA("Tool") then tool.Parent=backpack; count+=1 end end
    end
    notify((equip and "Equipped " or "Unequipped ")..count.." tool(s)")
end
local function giveAllEquipment()
    getBestTool(); task.wait(0.15); give("Armor"); task.wait(0.15)
    for _=1,5 do fire("RainbowWhatStat","Speed"); fire("RainbowWhatStat","Strength") end
    task.wait(0.15); equipAllTools(false)
    for _=1,15 do give("GoldPizza"); task.wait(0.05) end
    notify("Equipment and training requests completed; server acceptance is unverified")
end
local function healAllPlayers()
    equipAllTools(false); task.wait(0.2); give("GoldenApple"); task.wait(0.5)
    local player=services() and services().Players.LocalPlayer
    if not equipTool(player,"GoldenApple") then notify("Golden Apple was not granted; heal-all request skipped","Warning"); return end
    task.wait(0.3); fire("HealTheNoobs")
end
local function collectOutsideItems()
    local s=services(); local player=s and s.Players.LocalPlayer
    local character=player and player.Character; local root=character and character:FindFirstChild("HumanoidRootPart")
    local folder=s and s.Workspace:FindFirstChild("OutsideParts")
    if not root or not folder then notify("Outside item area or character root unavailable","Warning"); return end
    local original=root.CFrame; local count=0
    for _,obj in ipairs(folder:GetChildren()) do
        local detector=obj:FindFirstChildWhichIsA("ClickDetector",true)
        local part=obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart",true)
        if detector and part then
            pcall(function() root.CFrame=part.CFrame+Vector3.new(0,2,0) end)
            if type(fireclickdetector)=="function" then pcall(function() fireclickdetector(detector) end); count+=1 end
            task.wait(0.08)
        end
    end
    if root.Parent then root.CFrame=original end
    notify(type(fireclickdetector)=="function" and ("Visited "..count.." outside item(s)") or "Executor click-detector support unavailable; position restored","Info")
end
local function goldenAppleBadge()
    local s=services(); local folder=s and s.Workspace:FindFirstChild("FallenTrees")
    local remote=event("RoadMissionEvent")
    if folder and remote then
        for _,tree in ipairs(folder:GetChildren()) do local part=tree:FindFirstChild("TreeHitPart"); if part and part:IsA("BasePart") then pcall(function() remote:FireServer(1,part,5) end) end end
    end
    local apple=s and s.Workspace:FindFirstChild("GoldenApple")
    local detector=apple and apple:FindFirstChildWhichIsA("ClickDetector",true)
    if detector and type(fireclickdetector)=="function" then pcall(function() fireclickdetector(detector) end); notify("Golden Apple interaction requested")
    else notify("Golden Apple has not spawned or click-detector support is unavailable","Warning") end
end
local function clickPete()
    local s=services(); local pete=s and s.Workspace:FindFirstChild("UnclePete")
    local detector=pete and pete:FindFirstChildWhichIsA("ClickDetector",true)
    if not detector then notify("Uncle Pete or his ClickDetector is unavailable", "Warning"); return false end
    if type(fireclickdetector)~="function" then notify("Executor click-detector support is unavailable", "Warning"); return false end
    local ok,err=pcall(function() fireclickdetector(detector) end)
    if not ok then notify(tostring(err),"Warning") end
    return ok
end
local function collectCashOnce()
    local s=services(); local player=s and s.Players.LocalPlayer
    local character=player and player.Character; local root=character and character:FindFirstChild("HumanoidRootPart")
    if not root then return 0 end
    local count=0
    for _,part in ipairs(s.Workspace:GetChildren()) do
        if part:IsA("BasePart") and part.Name=="Part" and part:FindFirstChild("TouchInterest") and part:FindFirstChild("Weld") and part.Transparency==1 then
            if type(firetouchinterest)=="function" then
                local ok=pcall(function() firetouchinterest(root,part,0); firetouchinterest(root,part,1) end)
                if ok then count+=1 end
            end
        end
    end
    return count
end
local function spawnKitchenFood(item)
    local slot=runtime and runtime.State:Get("settings.breakin2.foodSlot") or 1
    slot=math.clamp(tonumber(slot) or 1,0,4)
    local item2=item=="BloxyPack" and "BloxyPack" or "Pizza"
    fire("OutsideFood",6,{item2=item2,placement=slot})
end
local function requestSelfDamage()
    local amount=runtime and runtime.State:Get("settings.breakin2.damageAmount") or 5
    amount=math.clamp(tonumber(amount) or 5,0,200)
    fire("Energy",-amount,false,false)
end
local function slip()
    fire("IceSlip",Vector3.new(0,0,0))
end
local function teleportPrivateLobby()
    local s=services(); local player=s and s.Players.LocalPlayer; local teleport=s and s.TeleportService
    if not (player and teleport) then notify("Teleport service unavailable","Warning"); return end
    local ok,err=pcall(function() teleport:Teleport(14775231477,player) end)
    notify(ok and "Private lobby teleport requested" or tostring(err),ok and "Info" or "Warning")
end
local function requestHealSelf()
    give("Pizza")
    task.wait(0.25)
    fire("Energy",25,"Pizza")
end
local function requestHealAll()
    local player=services() and services().Players.LocalPlayer
    give("GoldenApple"); task.wait(0.5)
    if equipTool(player,"GoldenApple") then fire("HealTheNoobs") else notify("Golden Apple was not granted; heal-all request skipped","Warning") end
end
local function attackHostiles()
    local s=services(); local hit=event("HitBadguy"); if not (s and hit) then return 0 end
    local count=0
    for _,folderName in ipairs({"BadGuys","BadGuysBoss","BadGuysFront"}) do
        local folder=s.Workspace:FindFirstChild(folderName)
        if folder then for _,npc in ipairs(folder:GetChildren()) do
            local hum=npc:IsA("Model") and npc:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health>0 then pcall(function() hit:FireServer(npc,64.8,4) end); count+=1 end
        end end
    end
    return count
end
local gameplayControls={
    {Caption="Selected item",Control="Dropdown",StatePath="settings.breakin2.selectedItem",Value="MedKit",Options={"MedKit","Key","GoldKey","Louise","Lollipop","Chips","GoldenApple","Pizza","GoldPizza","RainbowPizza","Book","Phone","Cookie","Apple","BloxyCola","Ladder","Battery","Crowbar1","Crowbar2","Bat","Pitchfork","Hammer","Wrench","Broom","Armor"},Searchable=true,Width=190},
    {Caption="Request selected",Control="Button",Label="REQUEST SELECTED ITEM",Width=175,OnClick=function() local name=runtime and runtime.State:Get("settings.breakin2.selectedItem") or "MedKit"; give(name) end},
    {Caption="Med Kit",Control="Button",Label="REQUEST MED KIT",Width=145,OnClick=function() give("MedKit") end},
    {Caption="Food",Control="Button",Label="REQUEST PIZZA",Width=130,OnClick=function() give("Pizza") end},
    {Caption="Armor",Control="Button",Label="REQUEST ARMOR",Width=135,OnClick=function() give("Armor") end},
    {Caption="Weapon",Control="Button",Label="REQUEST HAMMER",Width=145,OnClick=function() give("Hammer") end},
    {Caption="Strength",Control="Button",Label="TRAIN STRENGTH",Width=145,OnClick=function() fire("RainbowWhatStat","Strength") end},
    {Caption="Speed",Control="Button",Label="TRAIN SPEED",Width=120,OnClick=function() fire("RainbowWhatStat","Speed") end},
    {Caption="Heal",Control="Button",Label="HEAL SELF",Width=115,OnClick=function()
        give("Pizza"); task.delay(0.25,function() local obj=event("Energy"); if obj then pcall(function() obj:FireServer(25,"Pizza") end) end end)
    end},
    {Caption="Break trees",Control="Button",Label="BREAK FALLEN TREES",Width=160,OnClick=function()
        local s=services(); local folder=s and s.Workspace:FindFirstChild("FallenTrees"); local remote=event("RoadMissionEvent")
        if not folder or not remote then return end
        local n=0; for _,tree in ipairs(folder:GetChildren()) do local part=tree:FindFirstChild("TreeHitPart"); if part and part:IsA("BasePart") then pcall(function() remote:FireServer(1,part,5) end); n+=1 end end
        notify("Sent one hit request for "..n.." tree(s)")
    end},
    {Caption="NPC combat",Control="Button",Label="ATTACK HOSTILE NPCs",Width=165,OnClick=function()
        local s=services(); local remote=event("HitBadguy"); if not s or not remote then return end
        local count=0
        for _,folderName in ipairs({"BadGuys","BadGuysBoss","BadGuysFront"}) do local folder=s.Workspace:FindFirstChild(folderName); if folder then for _,npc in ipairs(folder:GetChildren()) do if npc:IsA("Model") and npc:FindFirstChildOfClass("Humanoid") and npc:FindFirstChildOfClass("Humanoid").Health>0 then pcall(function() remote:FireServer(npc,64.8,4) end); count+=1 end end end end
        notify("Sent one combat request for "..count.." hostile NPC(s); server validation applies")
    end},
    {Caption="Collect cash",Control="Button",Label="COLLECT CASH DROPS",Width=155,OnClick=function()
        local s=services(); local player=s and s.Players.LocalPlayer; local root=player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
        if not root then notify("Character root unavailable","Warning"); return end
        local count=0; for _,part in ipairs(s.Workspace:GetChildren()) do if part.Name=="Part" and part:IsA("BasePart") and part:FindFirstChild("TouchInterest") and part:FindFirstChild("Weld") and part.Transparency==1 then pcall(function() root.CFrame=part.CFrame end); count+=1 end end
        notify("Visited "..count.." cash-drop part(s); server collection is unverified")
    end},
    {Caption="Secret ending",Control="Button",Label="REQUEST SECRET ENDING",Width=170,OnClick=function()
        for _,name in ipairs({"HatCollected","MaskCollected","CrowbarCollected"}) do fire("LarryEndingEvent",name,true) end
    end},
    {Caption="Twando",Control="Button",Label="HELP TWANDO",Width=125,OnClick=getDog},
    {Caption="Agent Bradley",Control="Button",Label="HELP AGENT BRADLEY",Width=155,OnClick=getAgent},
    {Caption="Uncle Pete",Control="Button",Label="HELP UNCLE PETE",Width=145,OnClick=getUncle},
    {Caption="Best weapon",Control="Button",Label="GET BEST WEAPON",Width=145,OnClick=getBestTool},
    {Caption="All equipment",Control="Button",Label="GET ALL EQUIPMENT",Width=155,OnClick=giveAllEquipment},
    {Caption="Heal all",Control="Button",Label="HEAL ALL PLAYERS",Width=150,OnClick=healAllPlayers},
    {Caption="Outside items",Control="Button",Label="COLLECT OUTSIDE ITEMS",Width=170,OnClick=collectOutsideItems},
    {Caption="Golden Apple",Control="Button",Label="GOLDEN APPLE BADGE",Width=165,OnClick=goldenAppleBadge},
    {Caption="Equip tools",Control="Button",Label="EQUIP ALL TOOLS",Width=140,OnClick=function() equipAllTools(true) end},
    {Caption="Unequip tools",Control="Button",Label="UNEQUIP ALL TOOLS",Width=145,OnClick=function() equipAllTools(false) end},
    {Caption="Kitchen food slot",Control="Slider",StatePath="settings.breakin2.foodSlot",Value=1,Minimum=0,Maximum=4,Step=1,Width=190},
    {Caption="Pizza box",Control="Button",Label="SPAWN PIZZA BOX",Width=145,OnClick=function() spawnKitchenFood("Pizza") end},
    {Caption="Bloxy Cola",Control="Button",Label="SPAWN BLOXY COLA",Width=150,OnClick=function() spawnKitchenFood("BloxyPack") end},
    {Caption="Uncle Pete",Control="Button",Label="CLAIM PETE QUEST",Width=145,OnClick=clickPete},
    {Caption="Cash",Control="Button",Label="COLLECT CASH DROPS",Width=155,OnClick=function() notify("Cash touch requests: "..collectCashOnce()) end},
    {Caption="Damage amount",Control="Slider",StatePath="settings.breakin2.damageAmount",Value=5,Minimum=0,Maximum=200,Step=1,Width=190},
    {Caption="Self damage",Control="Button",Label="DAMAGE SELF",Width=125,OnClick=requestSelfDamage},
    {Caption="Slip",Control="Button",Label="TRIGGER ICE SLIP",Width=135,OnClick=slip},
    {Caption="Private lobby",Control="Button",Label="TELEPORT TO PRIVATE LOBBY",Width=190,OnClick=teleportPrivateLobby},
    {Caption="Dream Team",Control="Button",Label="RUN DREAM TEAM ROUTE",Width=180,OnClick=function() getDog(); task.wait(2); getAgent(); task.wait(1); getUncle() end},
    {Caption="Avoid Humiliation",Control="Button",Label="RUN FULL PREPARATION ROUTE",Width=195,OnClick=function() giveAllEquipment(); task.wait(2); getDog(); task.wait(2); getAgent(); task.wait(1); getUncle() end},
}
return {
    {Name="BreakIn2Gameplay",Description="Inventory, training, healing, barricade, NPC, cash and secret-ending interactions from the supplied source",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Group",Title="Gameplay & Progression",Collapsible=true,Collapsed=false,Gap=5,Width=245,Controls=gameplayControls},Init=function(env) runtime=env.Jkrouzt end},
    {Name="BreakIn2Navigation",Description="Source-derived Break In 2 location shortcuts; use Universal Noclip when needed",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Group",Title="Location Shortcuts",Collapsible=true,Collapsed=true,Gap=5,Width=245,Controls=navControls},Init=function(env) runtime=env.Jkrouzt end},
    {Name="BreakIn2AutoCash",Description="Automatically collects visible cash touch drops at a restrained interval",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) env.Scope:Spawn(function() while true do collectCashOnce(); task.wait(1.25) end end) end},
    {Name="BreakIn2AutoPeteQuest",Description="Automatically clicks Uncle Pete's quest interaction every ten seconds",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) env.Scope:Spawn(function() while true do clickPete(); task.wait(10) end end) end},
    {Name="BreakIn2LoopSelfHeal",Description="Repeats the source Pizza self-heal request at a restrained interval",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) env.Scope:Spawn(function() while true do requestHealSelf(); task.wait(1.5) end end) end},
    {Name="BreakIn2LoopHealAll",Description="Repeats the Golden Apple and HealTheNoobs request at a restrained interval",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) env.Scope:Spawn(function() while true do requestHealAll(); task.wait(8) end end) end},
    {Name="BreakIn2LoopHostileCombat",Description="Repeats one server-validated NPC hit request per living hostile at a restrained interval",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=function(env) env.Scope:Spawn(function() while true do local n=attackHostiles(); if n==0 then task.wait(1.5) else task.wait(1.5) end end end) end},
}
