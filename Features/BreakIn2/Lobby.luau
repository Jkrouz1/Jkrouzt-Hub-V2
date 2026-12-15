-- Break In 2 lobby role requests from the supplied source. Server-side entitlement checks remain authoritative.
local runtime
local function notify(text,level) if runtime and runtime.UI then runtime.UI:Notify("Break In 2 Lobby",text,level or "Info",5) end end
local function requestRole(roleItem,label)
    local rs=runtime and runtime.Services.ReplicatedStorage
    local folder=rs and rs:FindFirstChild("RemoteEvents")
    local remote=folder and folder:FindFirstChild("OutsideRole")
    if not remote or not remote:IsA("RemoteEvent") then notify("RemoteEvents.OutsideRole unavailable","Warning"); return end
    local ok,err=pcall(function() remote:FireServer(roleItem,true,false) end)
    notify(ok and (label.." role request sent; server entitlement checks apply") or tostring(err),ok and "Success" or "Warning")
end
return {{
    Name="BreakIn2LobbyRoleRequests",Description="Source-derived Hacker and Nerd Kid role requests; the server decides whether access is granted",Category="Break In 2",Type="Feature",DefaultState=false,
    UI={Control="Group",Title="Lobby Role Requests",Collapsible=true,Collapsed=false,Gap=5,Width=230,Controls={
        {Caption="Hacker role",Control="Button",Label="REQUEST HACKER ROLE",Width=175,OnClick=function() requestRole("Phone","Hacker") end},
        {Caption="Nerd Kid role",Control="Button",Label="REQUEST NERD KID ROLE",Width=185,OnClick=function() requestRole("Book","Nerd Kid") end},
    }},Init=function(env) runtime=env.Jkrouzt end,
}}
