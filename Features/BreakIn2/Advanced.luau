-- Break In 2: reversible local assistance and source-parity utilities.
local runtime
local function notify(text,level) if runtime and runtime.UI then runtime.UI:Notify("Break In 2",text,level or "Info",4) end end
local function services() return runtime and runtime.Services end
local function hiddenItemsEsp(env)
    local s=services(); local world=s and s.Workspace; local folder=world and world:FindFirstChild("Hidden")
    if not folder then notify("Workspace.Hidden is not present yet","Warning"); return end
    local made={}
    local function add(obj)
        if not obj:IsA("Model") and not obj:IsA("BasePart") then return end
        if made[obj] then return end
        local h=Instance.new("Highlight"); h.Name="JkrouztHiddenItemHighlight"; h.FillColor=Color3.fromRGB(255,0,255); h.OutlineColor=Color3.fromRGB(0,0,255); h.FillTransparency=0.15; h.OutlineTransparency=0; h.Adornee=obj; h.Parent=obj
        made[obj]=h
    end
    for _,obj in ipairs(folder:GetChildren()) do add(obj) end
    env.Scope:Connect(folder.ChildAdded,add)
    env.Scope:OnCleanup(function() for _,h in pairs(made) do if h and h.Parent then h:Destroy() end end; table.clear(made) end)
end
local function fullBright(env)
    local lighting=services() and services().Lighting
    if not lighting then error("Lighting service unavailable",0) end
    local old={Brightness=lighting.Brightness,FogEnd=lighting.FogEnd,GlobalShadows=lighting.GlobalShadows}
    pcall(function() lighting.Brightness=2; lighting.FogEnd=1000000; lighting.GlobalShadows=false end)
    env.Scope:OnCleanup(function() pcall(function() lighting.Brightness=old.Brightness; lighting.FogEnd=old.FogEnd; lighting.GlobalShadows=old.GlobalShadows end) end)
    notify("Full Bright enabled locally; original lighting restores on disable")
end
local function bringHostiles()
    local s=services(); local player=s and s.Players.LocalPlayer; local root=player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if not root then notify("Character root unavailable","Warning"); return end
    local count=0
    for _,folderName in ipairs({"BadGuys","BadGuysBoss","BadGuysFront"}) do
        local folder=s.Workspace:FindFirstChild(folderName)
        if folder then for _,npc in ipairs(folder:GetChildren()) do
            local hum=npc:IsA("Model") and npc:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health>0 then
                local offset=CFrame.new((count%3-1)*4,0,-6-math.floor(count/3)*4)
                pcall(function() npc:PivotTo(root.CFrame*offset) end); count+=1
            end
        end end
    end
    notify("Moved "..count.." hostile NPC model(s) locally; server position may correct")
end
return {
    {Name="BreakIn2HiddenItemsESP",Description="Highlights hidden item models and parts; highlights are removed on disable",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=hiddenItemsEsp},
    {Name="BreakIn2FullBright",Description="Improves local scene visibility and restores original Lighting properties on disable",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=fullBright},
    {Name="BreakIn2BringHostilesLocal",Description="Moves hostile NPC models near the local player for local testing; server may correct positions",Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Button",Label="BRING HOSTILE NPCs",Width=175,OnClick=bringHostiles},Init=function(env) runtime=env.Jkrouzt end},
}
