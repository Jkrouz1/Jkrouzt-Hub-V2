-- Brookhaven own-house discovery, navigation and non-destructive one-shot interactions.
local ctx = ...
local runtime
local function ownLot(jk)
    local player = jk.Services.Players.LocalPlayer
    local lots = jk.Services.Workspace:FindFirstChild("001_Lots")
    local lot = lots and player and lots:FindFirstChild(player.Name .. "House")
    if not lot then return nil, nil, "Your own lot was not found" end
    local picked = lot:FindFirstChild("HousePickedByPlayer")
    local house = picked and picked:FindFirstChild("HouseModel")
    if not house or not house:IsA("Model") then return lot, nil, "Your active HouseModel was not found" end
    return lot, house
end
local function notify(jk, text, level)
    if jk and jk.UI then jk.UI:Notify("Brookhaven House", text, level or "Info", 4) end
end
local function moveTo(jk, cf)
    local player = jk.Services.Players.LocalPlayer
    local character = player and player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or humanoid.Health <= 0 or not root then return false, "Living character unavailable" end
    if typeof(cf) ~= "CFrame" then return false, "Destination CFrame unavailable" end
    local target = cf.Position + Vector3.new(0, 4, 0)
    local rotation = root.CFrame - root.CFrame.Position
    local ok, err = pcall(function() character:PivotTo(CFrame.new(target) * rotation) end)
    return ok, err
end
local function houseAction(action, label)
    local jk = runtime
    if not jk then return end
    local _, house, houseErr = ownLot(jk)
    if not house then notify(jk, houseErr, "Warning"); return end
    local folder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
    local remote = folder and folder:FindFirstChild("1Player1sHous1e")
    if not remote or not remote:IsA("RemoteEvent") then notify(jk, "House RemoteEvent unavailable", "Warning"); return end
    local ok, err = pcall(function() remote:FireServer(action) end)
    notify(jk, ok and (label .. " request sent; server acceptance unverified") or tostring(err), ok and "Success" or "Warning")
end
return {
    {
        Name = "BrookhavenHouseNavigation", Description = "Find and navigate only to your own active Brookhaven house and safe",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Own House · Navigation", Collapsible = true, Collapsed = true, Controls = {
            { Caption = "Scan", Control = "Button", Label = "SCAN MY HOUSE", Width = 132, OnClick = function()
                local jk = runtime; if not jk then return end
                local _, house, err = ownLot(jk)
                notify(jk, house and ("Own active house found: " .. house.Name) or err, house and "Success" or "Warning")
            end },
            { Caption = "Above house", Control = "Button", Label = "TELEPORT ABOVE MY HOUSE", Width = 160, OnClick = function()
                local jk = runtime; if not jk then return end
                local _, house, err = ownLot(jk); if not house then notify(jk, err, "Warning"); return end
                local ok, cf, size = pcall(function() return house:GetBoundingBox() end)
                if not ok or not cf or not size then notify(jk, "House bounds unavailable", "Warning"); return end
                local moved, moveErr = moveTo(jk, CFrame.new(cf.Position + Vector3.new(0, size.Y * 0.5 + 3, 0)))
                notify(jk, moved and "Local movement requested; server correction possible" or tostring(moveErr), moved and "Success" or "Warning")
            end },
            { Caption = "My safe", Control = "Button", Label = "TELEPORT TO MY SAFE", Width = 150, OnClick = function()
                local jk = runtime; if not jk then return end
                local lot, _, err = ownLot(jk); if not lot then notify(jk, err, "Warning"); return end
                local safe = lot:FindFirstChild("001_Safe", true)
                if not safe or not (safe:IsA("BasePart") or safe:IsA("Model")) then notify(jk, "001_Safe not found in your lot", "Warning"); return end
                local ok, cf = pcall(function() return safe:IsA("BasePart") and safe.CFrame or safe:GetPivot() end)
                if not ok then notify(jk, "Safe pivot unavailable", "Warning"); return end
                local moved, moveErr = moveTo(jk, cf)
                notify(jk, moved and "Local movement requested; server correction possible" or tostring(moveErr), moved and "Success" or "Warning")
            end },
        } },
        Init = function(env) runtime = env.Jkrouzt end,
    },
    {
        Name = "BrookhavenHouseInteractions", Description = "One-shot GarageDoor and Curtains actions for your own active house",
        Category = "Brookhaven", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Own House · Interactions & Customization", Collapsible = true, Collapsed = true, Controls = {
            { Caption = "Garage", Control = "Button", Label = "TOGGLE GARAGE DOOR", Width = 150, OnClick = function() houseAction("GarageDoor", "Garage door") end },
            { Caption = "Curtains", Control = "Button", Label = "TOGGLE CURTAINS", Width = 130, OnClick = function() houseAction("Curtains", "Curtains") end },
            { Caption = "House color", Control = "Dropdown", StatePath = "settings.brookhaven.houseColor", Value = "White", Options = {"White", "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Black"}, Width = 140 },
            { Caption = "Apply house color", Control = "Button", Label = "APPLY HOUSE COLOR", Width = 145, OnClick = function()
                local jk = runtime; if not jk then return end
                local palette = { White=Color3.fromRGB(245,245,245), Red=Color3.fromRGB(255,65,65), Orange=Color3.fromRGB(255,145,45), Yellow=Color3.fromRGB(255,220,55), Green=Color3.fromRGB(65,220,115), Blue=Color3.fromRGB(65,125,255), Purple=Color3.fromRGB(165,85,255), Pink=Color3.fromRGB(255,95,180), Black=Color3.fromRGB(25,25,30) }
                local _, house, err = ownLot(jk); if not house then notify(jk, err, "Warning"); return end
                local folder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
                local remote = folder and folder:FindFirstChild("1Player1sHous1e")
                if not remote or not remote:IsA("RemoteEvent") then notify(jk, "House RemoteEvent unavailable", "Warning"); return end
                local selected = jk.State:Get("settings.brookhaven.houseColor") or "White"
                local ok, callErr = pcall(function() remote:FireServer("ColorPickHouse", palette[selected]) end)
                notify(jk, ok and ("House color request sent: " .. selected) or tostring(callErr), ok and "Success" or "Warning")
            end },
            { Caption = "Business name", Control = "TextInput", StatePath = "settings.brookhaven.houseName", Value = "Home Sweet Home", Placeholder = "Enter a house/business name", MaxLength = 30, Width = 190 },
            { Caption = "Apply business name", Control = "Button", Label = "APPLY HOUSE NAME", Width = 145, OnClick = function()
                local jk = runtime; if not jk then return end
                local _, house, err = ownLot(jk); if not house then notify(jk, err, "Warning"); return end
                local text = tostring(jk.State:Get("settings.brookhaven.houseName") or ""):sub(1, 30)
                if text:gsub("%s", "") == "" then notify(jk, "Enter a non-empty house name", "Warning"); return end
                local folder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
                local remote = folder and folder:FindFirstChild("1RPHous1eEven1t")
                if not remote or not remote:IsA("RemoteEvent") then notify(jk, "House-name RemoteEvent unavailable", "Warning"); return end
                local ok, callErr = pcall(function() remote:FireServer("BusinessName", text) end)
                notify(jk, ok and "House name request sent; server rules still apply" or tostring(callErr), ok and "Success" or "Warning")
            end },
            { Caption = "House text color", Control = "Dropdown", StatePath = "settings.brookhaven.houseTextColor", Value = "White", Options = {"White", "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Black"}, Width = 140 },
            { Caption = "Apply text color", Control = "Button", Label = "APPLY TEXT COLOR", Width = 145, OnClick = function()
                local jk = runtime; if not jk then return end
                local _, house, err = ownLot(jk); if not house then notify(jk, err, "Warning"); return end
                local palette = { White=Color3.fromRGB(245,245,245), Red=Color3.fromRGB(255,65,65), Orange=Color3.fromRGB(255,145,45), Yellow=Color3.fromRGB(255,220,55), Green=Color3.fromRGB(65,220,115), Blue=Color3.fromRGB(65,125,255), Purple=Color3.fromRGB(165,85,255), Pink=Color3.fromRGB(255,95,180), Black=Color3.fromRGB(25,25,30) }
                local selected = jk.State:Get("settings.brookhaven.houseTextColor") or "White"
                local folder = jk.Services.ReplicatedStorage:FindFirstChild("RE")
                local remote = folder and folder:FindFirstChild("1RPHous1eEven1tColo1r")
                if not remote or not remote:IsA("RemoteEvent") then notify(jk, "House text-color RemoteEvent unavailable", "Warning"); return end
                local ok, callErr = pcall(function() remote:FireServer("PickingBusinessNameColor", palette[selected]) end)
                notify(jk, ok and ("House text-color request sent: " .. selected) or tostring(callErr), ok and "Success" or "Warning")
            end },
        } },
        Init = function(env) runtime = env.Jkrouzt end,
    },
}
