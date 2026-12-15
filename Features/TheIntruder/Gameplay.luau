-- The Intruder: source-derived survival assistance and threat monitoring.
-- Movement primitives (Noclip, InfiniteJump, WalkSpeed, JumpPower, AntiIdle) are supplied by Universal.
-- The pack is matched by UniverseId (see Games/3109731140), so it stays available in every place of the experience.
-- Monitors therefore wait for their workspace values to appear instead of failing at once: an enabled feature
-- attaches by itself when the match place finishes loading and only warns if the value never shows up.
local runtime
local function notify(text, level)
    if runtime and runtime.UI then runtime.UI:Notify("The Intruder", text, level or "Info", 5) end
end
local function findValue(folderName, valueName)
    local workspace=runtime and runtime.Services.Workspace
    local folder=workspace and workspace:FindFirstChild(folderName)
    return folder and folder:FindFirstChild(valueName)
end
local function awaitValue(folderName,valueName,timeout)
    local deadline=os.clock()+(timeout or 25)
    repeat
        local value=findValue(folderName,valueName)
        if value and value:IsA("ValueBase") then return value end
        task.wait(0.5)
    until os.clock()>=deadline
    return nil
end
local function deferred(fn)
    return function(env,...)
        local args=table.pack(...)
        env.Scope:Spawn(function() fn(env,table.unpack(args,1,args.n)) end)
    end
end
local function intruderLocation()
    local value=findValue("Values","intruderPos")
    return value and tostring(value.Value) or "Unknown"
end
local function getPlayer() return runtime and runtime.Services.Players.LocalPlayer end
local function getHumanoid()
    local player=getPlayer(); local char=player and player.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end
local function makeButton(caption,label,fn,width)
    return {Caption=caption,Control="Button",Label=label,Width=width or 150,OnClick=fn}
end
local function changeValueRemote()
    local rs=runtime and runtime.Services.ReplicatedStorage
    local remote=rs and rs:FindFirstChild("changeValue")
    return remote and remote:IsA("RemoteEvent") and remote or nil
end
local function requestValueChange(valueObject,newValue)
    local remote=changeValueRemote()
    if not remote then notify("ReplicatedStorage.changeValue unavailable","Warning"); return false end
    local ok,err=pcall(function() remote:FireServer(valueObject,newValue) end)
    if not ok then notify(tostring(err),"Warning") end
    return ok
end
local function autoHideMonitor(env)
    local inRoom=awaitValue("Values","isInRoom")
    if not inRoom or not inRoom:IsA("ValueBase") then notify("Room-presence signal unavailable","Warning"); return end
    env.Scope:Connect(inRoom.Changed,function(inside)
        if inside then notify("Intruder entered your room. Turn off the light and close the closet.","Warning") end
    end)
end
local function triggerPrompt(prompt)
    if not prompt or not prompt:IsA("ProximityPrompt") then return false end
    local original=prompt.HoldDuration
    local ok=pcall(function()
        prompt.HoldDuration=0
        prompt:InputHoldBegin(); task.wait(0.05); prompt:InputHoldEnd()
    end)
    pcall(function() prompt.HoldDuration=original end)
    return ok
end
local function autoHide(env)
    local workspace=runtime.Services.Workspace
    local inRoom=awaitValue("Values","isInRoom")
    if not inRoom or not inRoom:IsA("ValueBase") then notify("Room-presence signal unavailable","Warning"); return end
    local busy=false
    env.Scope:Connect(inRoom.Changed,function(inside)
        if not inside or busy then return end
        busy=true
        env.Scope:Spawn(function()
            local map=workspace:FindFirstChild("Map")
            local light=map and map:FindFirstChild("LightSwitch")
            local closet=map and map:FindFirstChild("ClosetDoor")
            local player=getPlayer(); local root=player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
            local lightPrompt=light and light:FindFirstChild("UpSwitch") and light.UpSwitch:FindFirstChild("ProximityPrompt")
            local closePrompt=closet and closet:FindFirstChild("Handle") and closet.Handle:FindFirstChild("Close")
            if not root or not light or not light:FindFirstChild("isOn") or not lightPrompt then
                notify("Auto-hide could not find the character, light state, or switch prompt","Warning"); busy=false; return
            end
            root.CFrame=CFrame.new(9,4,-8)
            local deadline=os.clock()+5
            while light.isOn.Value and os.clock()<deadline do
                if not triggerPrompt(lightPrompt) then break end
                task.wait(0.2)
            end
            root.CFrame=CFrame.new(-6,4,2)
            if closet and closet:FindFirstChild("isOpen") and closet.isOpen.Value and closePrompt then triggerPrompt(closePrompt) end
            notify("Auto-hide sequence attempted; verify the closet and lights in game")
            busy=false
        end)
    end)
end
local function intruderMonitor(env)
    local value=awaitValue("Values","intruderPos")
    if not value or not value:IsA("ValueBase") then notify("Intruder position value unavailable","Warning"); return end
    notify("Threat monitor active. Current location: "..tostring(value.Value))
    env.Scope:Connect(value.Changed,function(position) notify("Intruder moved to: "..tostring(position),"Warning") end)
end
local function powerMonitor(env,autoFix)
    local value=awaitValue("Events","isPowerDown")
    if not value or not value:IsA("ValueBase") then notify("Power state value unavailable","Warning"); return end
    local function changed(down)
        if not down then return end
        if autoFix then
            local ok=requestValueChange(value,false)
            if ok then pcall(function() value.Value=false end); notify("Electricity restore request sent")
            else notify("Power failure detected; use the in-game switch","Warning") end
        else notify("Power failure detected. Restore electricity using the in-game switch.","Warning") end
    end
    if autoFix and value.Value==true then changed(true) end
    env.Scope:Connect(value.Changed,changed)
end
local function instantPrompt(env)
    local service=runtime and runtime.Services.ProximityPromptService
    if not service then notify("ProximityPromptService unavailable","Warning"); return end
    local originals=setmetatable({}, {__mode="k"})
    local function set(prompt)
        if not prompt or not prompt:IsA("ProximityPrompt") then return end
        if originals[prompt]==nil then originals[prompt]=prompt.HoldDuration end
        prompt.HoldDuration=0
    end
    env.Scope:Connect(service.PromptShown,set)
    for _,obj in ipairs(runtime.Services.Workspace:GetDescendants()) do if obj:IsA("ProximityPrompt") then set(obj) end end
    env.Scope:Connect(runtime.Services.Workspace.DescendantAdded,function(obj) if obj:IsA("ProximityPrompt") then set(obj) end end)
    env.Scope:OnCleanup(function() for prompt,value in pairs(originals) do if prompt.Parent then pcall(function() prompt.HoldDuration=value end) end end end)
end
local function anxietyAssist(env)
    local anxiety=awaitValue("Events","Anxiety")
    local amount=findValue("Events","AnxietyAmount")
    if not anxiety or not anxiety:IsA("ValueBase") then notify("Anxiety value unavailable","Warning"); return end
    local function zero(value) if value and value:IsA("ValueBase") and value.Value~=0 then pcall(function() value.Value=0 end) end end
    zero(anxiety); zero(amount)
    env.Scope:Connect(anxiety.Changed,function() zero(anxiety) end)
    if amount and amount:IsA("ValueBase") then env.Scope:Connect(amount.Changed,function() zero(amount) end) end
end
local function awarenessAssist(env)
    local awareness=awaitValue("Events","IntruderAwareness")
    if not awareness or not awareness:IsA("ValueBase") then notify("Awareness value unavailable","Warning"); return end
    local function zero()
        requestValueChange(awareness,0)
        pcall(function() awareness.Value=0 end)
    end
    zero()
    env.Scope:Connect(awareness.Changed,function(value) if value~=0 then zero() end end)
end
return {
    {Name="TheIntruderThreatMonitor",Description="Tracks intruderPos and sends local alerts",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(intruderMonitor)},
    {Name="TheIntruderRoomWarning",Description="Warns when isInRoom changes to occupied",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(autoHideMonitor)},
    {Name="TheIntruderAutoHide",Description="Turns off the light and closes the closet using the source-derived prompt sequence",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(autoHide)},
    {Name="TheIntruderPowerWarning",Description="Alerts when electricity fails",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(function(env) powerMonitor(env,false) end)},
    {Name="TheIntruderAutoFixElectricity",Description="Uses the reference changeValue remote to request power restoration",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(function(env) powerMonitor(env,true) end)},
    {Name="TheIntruderAnxietyAssist",Description="Maintains both Anxiety and AnxietyAmount at zero as in the reference",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(anxietyAssist)},
    {Name="TheIntruderAwarenessAssist",Description="Requests zero IntruderAwareness through changeValue and maintains the local value",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=deferred(awarenessAssist)},
    {Name="TheIntruderInstantInteractions",Description="Sets proximity prompt hold duration to zero and restores original values on disable",Category="The Intruder",Type="Feature",DefaultState=false,UI={Control="Toggle"},Init=function(env) runtime=env.Jkrouzt end,Start=instantPrompt},
    {Name="TheIntruderMovementStatus",Description="Shows movement values, intruder position, and power status; movement controls are in Universal",Category="The Intruder",Type="Feature",DefaultState=false,
        UI={Control="Group",Title="Survival Status",Collapsible=true,Collapsed=false,Controls={
            makeButton("Threat","INTRUDER LOCATION",function() notify("Intruder: "..intruderLocation()) end,145),
            makeButton("Movement","PLAYER STATUS",function() local h=getHumanoid(); notify(h and ("WalkSpeed: "..h.WalkSpeed.." | JumpPower: "..h.JumpPower) or "Humanoid unavailable") end,130),
            makeButton("Power","POWER STATUS",function() local v=findValue("Events","isPowerDown"); notify(v and (v.Value and "Power is down" or "Power is on") or "Power status unavailable") end,120),
        }},Init=function(env) runtime=env.Jkrouzt end},
}
