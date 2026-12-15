-- Break In 2 environment assistance. Changes are local and restored on disable.
local runtime
local function notify(text,level) if runtime and runtime.UI then runtime.UI:Notify("Break In 2",text,level or "Info",4) end end
local function setLocalPart(part,changes,saved)
    if not part or not part:IsA("BasePart") then return end
    if not saved[part] then saved[part]={CanTouch=part.CanTouch,CanCollide=part.CanCollide,LocalTransparencyModifier=part.LocalTransparencyModifier,CustomPhysicalProperties=part.CustomPhysicalProperties} end
    for key,value in pairs(changes) do pcall(function() part[key]=value end) end
end
local function restore(saved)
    for part,values in pairs(saved) do
        if part and part.Parent then
            for key,value in pairs(values) do pcall(function() part[key]=value end) end
        end
    end
    table.clear(saved)
end
local function feature(name,description,kind)
    return {Name=name,Description=description,Category="Break In 2",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,
        Start=function(env)
            local workspace=runtime.Services.Workspace
            local saved=setmetatable({}, {__mode="k"})
            local function apply(obj)
                if kind=="Wind" and obj.Name=="WavePart" then setLocalPart(obj,{CanTouch=false},saved)
                elseif kind=="Mud" and obj.Name=="Mud" and obj:IsA("BasePart") then setLocalPart(obj,{CanTouch=false},saved)
                elseif kind=="Hail" and obj:IsA("BasePart") then
                    local hails=workspace:FindFirstChild("Hails")
                    if hails and obj:IsDescendantOf(hails) then setLocalPart(obj,{CanTouch=false,LocalTransparencyModifier=1},saved) end
                elseif kind=="Slip" and obj:IsA("BasePart") then
                    local model=obj:FindFirstAncestorOfClass("Model")
                    local player=runtime.Services.Players.LocalPlayer
                    if model and model==player.Character then setLocalPart(obj,{CustomPhysicalProperties=PhysicalProperties.new(1,1,0,1,1)},saved) end
                end
            end
            if kind=="Wind" then local obj=workspace:FindFirstChild("WavePart"); if obj then apply(obj) end
            elseif kind=="Mud" then local area=workspace:FindFirstChild("BogArea"); local bog=area and area:FindFirstChild("Bog"); if bog then for _,obj in ipairs(bog:GetDescendants()) do apply(obj) end end
            elseif kind=="Hail" then local folder=workspace:FindFirstChild("Hails"); if folder then for _,obj in ipairs(folder:GetDescendants()) do apply(obj) end end
            elseif kind=="Slip" then local player=runtime.Services.Players.LocalPlayer; if player.Character then for _,obj in ipairs(player.Character:GetDescendants()) do apply(obj) end end; env.Scope:Connect(player.CharacterAdded,function(char) task.wait(0.25); for _,obj in ipairs(char:GetDescendants()) do apply(obj) end end) end
            env.Scope:Connect(workspace.DescendantAdded,function(obj) apply(obj) end)
            env.Scope:OnCleanup(function() restore(saved) end)
            notify(description.." enabled locally; server-side state is unchanged")
        end}
end
return {
    feature("BreakIn2AntiWind","Disables the local WavePart touch effect; restores it on disable","Wind"),
    feature("BreakIn2AntiMud","Disables local Mud touch effects; restores them on disable","Mud"),
    feature("BreakIn2AntiHail","Hides hail parts and disables their local touch; restores them on disable","Hail"),
    feature("BreakIn2AntiSlip","Increases local character part friction to reduce ice sliding; restores original physics on disable","Slip"),
}
