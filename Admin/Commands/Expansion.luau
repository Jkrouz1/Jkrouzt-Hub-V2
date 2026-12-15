-- Admin/Commands/Expansion: 49 additional bounded, local-client utilities.
-- No command invokes arbitrary source, remote discovery, or server-side mutation.
local ctx = ...
local AssetResolver = ctx.Require("UI/AssetResolver")
local SharedReach = ctx.Require("Core/SharedReach")
local GripController = ctx.Require("Core/GripController")
local flyConnection, flySpeed, flySaved = nil, 48, nil
local freecamConnection, freecamSaved = nil, nil
local savedTool = setmetatable({}, { __mode = "k" })
local savedParts = setmetatable({}, { __mode = "k" })
local savedCamera = nil

local function services(ctx) return ctx.Runtime and ctx.Runtime.Services end
local function localPlayer(ctx) local s = services(ctx); return s and s.Players and s.Players.LocalPlayer end
local function character(ctx) local p = localPlayer(ctx); return p and p.Character end
local function root(ctx) local c = character(ctx); return c and c:FindFirstChild("HumanoidRootPart") end
local function workspaceOf(ctx) local s = services(ctx); return s and s:Get("Workspace") end
local function camera(ctx) local w = workspaceOf(ctx); return w and w.CurrentCamera end
local function result(ctx, ok, message, code)
	return ok and ctx.Result.Success(message) or ctx.Result.Error(message, code or "ADMIN_UTILITY_FAILED")
end
local function findPart(ctx, query)
	local w = workspaceOf(ctx); if not w then return nil end
	local needle = tostring(query or ""):lower()
	for _, item in ipairs(w:GetDescendants()) do
		if item:IsA("BasePart") and item.Name:lower() == needle then return item end
	end
	for _, item in ipairs(w:GetDescendants()) do
		if item:IsA("BasePart") and item.Name:lower():find(needle, 1, true) then return item end
	end
	return nil
end
local function equippedTool(ctx)
	local c = character(ctx); if not c then return nil end
	for _, item in ipairs(c:GetChildren()) do if item:IsA("Tool") then return item end end
	return nil
end
local function seatAndRoot(ctx)
	local c = character(ctx); local h = c and c:FindFirstChildOfClass("Humanoid")
	local seat = h and h.SeatPart
	return seat, seat and seat.AssemblyRootPart
end
local function stopFly()
	if flyConnection then pcall(function() flyConnection:Disconnect() end); flyConnection = nil end
	if flySaved then
		local r = flySaved.Root
		if r and r.Parent then pcall(function() r.AssemblyLinearVelocity = Vector3.zero end) end
		flySaved = nil
	end
end
local function stopFreecam(ctx)
	if freecamConnection then pcall(function() freecamConnection:Disconnect() end); freecamConnection = nil end
	local c = (freecamSaved and freecamSaved.Camera) or (ctx and camera(ctx))
	if c and freecamSaved then
		pcall(function() c.CameraType = freecamSaved.Type; c.CameraSubject = freecamSaved.Subject; c.CFrame = freecamSaved.CFrame end)
	end
	freecamSaved = nil
end

local function definitions()
	local D = {}
	local function add(name, category, description, args, execute)
		D[#D + 1] = { Name = name, Category = category, Description = description, Arguments = args or {}, Execute = execute }
	end
	local number = function(name, min, max) return { Name = name, Type = "number", Required = true, Min = min, Max = max } end
	local stringArg = function(name) return { Name = name, Type = "string", Required = true } end

	add("unanchored", "Workspace", "List up to 50 unanchored BaseParts; read-only scan.", nil, function(ctx)
		local w = workspaceOf(ctx); if not w then return result(ctx, false, "Workspace unavailable.") end
		local rows = {}; for _, v in ipairs(w:GetDescendants()) do if v:IsA("BasePart") and not v.Anchored then rows[#rows+1] = v:GetFullName(); if #rows >= 50 then break end end end
		return ctx.Result.Info(#rows == 0 and "No unanchored parts found in the first scan window." or table.concat(rows, "\n"))
	end)
	add("partcount", "Workspace", "Count BaseParts in Workspace.", nil, function(ctx)
		local w = workspaceOf(ctx); if not w then return result(ctx, false, "Workspace unavailable.") end
		local n = 0; for _, v in ipairs(w:GetDescendants()) do if v:IsA("BasePart") then n += 1 end end
		return ctx.Result.Info(string.format("Workspace contains %d BaseParts.", n))
	end)
	add("partinfo", "Workspace", "Inspect the first BasePart matching a name.", {stringArg("name")}, function(ctx,a)
		local p=findPart(ctx,a[1]); if not p then return result(ctx,false,"Part not found.","PART_NOT_FOUND") end
		local v=p.Position; return ctx.Result.Info(string.format("%s\nClass: %s | Anchored: %s | CanCollide: %s | Transparency: %.2f\nPosition: %.2f, %.2f, %.2f",p:GetFullName(),p.ClassName,tostring(p.Anchored),tostring(p.CanCollide),p.Transparency,v.X,v.Y,v.Z))
	end)
	local function anchorCommand(name, value)
		add(name,"Workspace",value and "Anchor a named non-character part locally." or "Unanchor a named non-character part locally.",{stringArg("name")},function(ctx,a)
			local p=findPart(ctx,a[1]); if not p then return result(ctx,false,"Part not found.","PART_NOT_FOUND") end
			local c=character(ctx); if c and p:IsDescendantOf(c) then return result(ctx,false,"Character parts are protected by this command.") end
			if savedParts[p]==nil then savedParts[p]={Anchored=p.Anchored} end; p.Anchored=value
			return result(ctx,true,p:GetFullName()..(value and " anchored locally." or " unanchored locally; server replication is not guaranteed."))
		end)
	end
	anchorCommand("anchorpart",true); anchorCommand("unanchorpart",false)
	add("parttransparency","Workspace","Set local transparency on a named part.",{stringArg("name"),number("value",0,1)},function(ctx,a)
		local p=findPart(ctx,a[1]); if not p then return result(ctx,false,"Part not found.") end; if savedParts[p]==nil then savedParts[p]={Transparency=p.Transparency} end; p.Transparency=a[2]; return result(ctx,true,"Local transparency updated.")
	end)
	add("partcollision","Workspace","Set local CanCollide on a named part.",{stringArg("name"),{Name="enabled",Type="boolean",Required=true}},function(ctx,a)
		local p=findPart(ctx,a[1]); if not p then return result(ctx,false,"Part not found.") end; if savedParts[p]==nil then savedParts[p]={CanCollide=p.CanCollide} end; p.CanCollide=a[2]; return result(ctx,true,"Local CanCollide set to "..tostring(a[2])..".")
	end)
	add("partmaterial","Workspace","Set a named part to a valid Enum.Material value.",{stringArg("name"),stringArg("material")},function(ctx,a)
		local p=findPart(ctx,a[1]); local material=Enum.Material[a[2]]; if not p then return result(ctx,false,"Part not found.") end; if not material then return result(ctx,false,"Unknown material enum.") end; if savedParts[p]==nil then savedParts[p]={Material=p.Material} end; p.Material=material; return result(ctx,true,"Local material changed to "..material.Name..".")
	end)
	add("partcolor","Workspace","Set local part color using RGB values 0–255.",{stringArg("name"),number("r",0,255),number("g",0,255),number("b",0,255)},function(ctx,a)
		local p=findPart(ctx,a[1]); if not p then return result(ctx,false,"Part not found.") end; if savedParts[p]==nil then savedParts[p]={Color=p.Color} end; p.Color=Color3.fromRGB(a[2],a[3],a[4]); return result(ctx,true,"Local part color updated.")
	end)
	add("toolinfo","Tools","Inspect your currently equipped Tool.",nil,function(ctx)
		local t=equippedTool(ctx); if not t then return result(ctx,false,"No equipped Tool found.") end
		local h=t:FindFirstChild("Handle"); return ctx.Result.Info(string.format("%s | RequiresHandle=%s | Handle=%s",t:GetFullName(),tostring(t.RequiresHandle),h and h.ClassName or "none"))
	end)
	add("reach","Tools","Set the equipped Tool Handle's local visual scale (1x–5x); this does not extend server hit validation.",{number("scale",1,5)},function(ctx,a)
		local player=localPlayer(ctx); local ok,message=SharedReach.Apply(player,a[1]); return result(ctx,ok,message, "SHARED_REACH_FAILED")
	end)
	add("resetreach","Tools","Restore the equipped Tool Handle's original local visual size.",nil,function(ctx)
		local ok,message=SharedReach.Reset(localPlayer(ctx)); return result(ctx,ok,message, "SHARED_REACH_RESET_FAILED")
	end)
	add("toolhandle","Tools","Resize the equipped Tool Handle locally.",{number("size",0.2,5)},function(ctx,a)
		local t=equippedTool(ctx); local h=t and t:FindFirstChild("Handle"); if not h or not h:IsA("BasePart") then return result(ctx,false,"Equipped Tool has no BasePart Handle.") end
		if not savedTool[h] then savedTool[h]={Size=h.Size} end; h.Size=Vector3.new(a[1],a[1],a[1]); return result(ctx,true,"Local Tool Handle resized.")
	end)
	add("toolgrip","Tools","Set the equipped Tool Grip position through the shared local Grip controller.",{number("x",-3,3),number("y",-3,3),number("z",-3,3)},function(ctx,a)
		local t=equippedTool(ctx); if not t then return result(ctx,false,"Equip a Tool first.") end
		local ok,message=GripController.Apply(t,{X=a[1],Y=a[2],Z=a[3],RX=0,RY=0,RZ=0}); return result(ctx,ok,message,"TOOL_GRIP_FAILED")
	end)
	add("resettool","Tools","Restore saved local Tool Handle size and Grip values, including Shared Reach visual adjustments.",nil,function(ctx)
		local restored=0
		-- Shared Reach may have captured a Handle after toolhandle changed its size.
		-- Restore that intermediate baseline first, then let the legacy Admin baseline win.
		restored += SharedReach.ResetAll()
		restored += GripController.ResetAll()
		for obj,props in pairs(savedTool) do
			if obj and obj.Parent then
				for k,v in pairs(props) do pcall(function() obj[k]=v end); restored+=1 end
				savedTool[obj]=nil
			end
		end
		return result(ctx,true,"Restored "..restored.." saved Tool property value(s).")
	end)
	add("toolsearch","Tools","Find Tools in your Backpack and character by name.",{stringArg("name")},function(ctx,a)
		local p=localPlayer(ctx); if not p then return result(ctx,false,"LocalPlayer unavailable.") end; local found={}; local backpack=p:FindFirstChildOfClass("Backpack"); local containers={}; if backpack then containers[#containers+1]=backpack end; if p.Character then containers[#containers+1]=p.Character end; for _,container in ipairs(containers) do for _,v in ipairs(container:GetChildren()) do if v:IsA("Tool") and v.Name:lower():find(a[1]:lower(),1,true) then found[#found+1]=v.Name end end end
		return ctx.Result.Info(#found>0 and table.concat(found,"\n") or "No matching Tools found.")
	end)
	add("cameranoclip","Camera","Toggle a local Scriptable free camera that moves independently through geometry; WASD + Space/Ctrl.",nil,function(ctx)
		if freecamConnection then stopFreecam(ctx); return result(ctx,true,"Free camera stopped and the previous camera restored.") end
		local c=camera(ctx); local run=services(ctx) and services(ctx):Get("RunService"); local uis=services(ctx) and services(ctx):Get("UserInputService")
		if not c or not run or not uis then return result(ctx,false,"Camera, RunService or input service unavailable.") end
		freecamSaved={Camera=c,Type=c.CameraType,Subject=c.CameraSubject,CFrame=c.CFrame}; local position=c.CFrame.Position; local rotation=c.CFrame.Rotation
		c.CameraType=Enum.CameraType.Scriptable
		freecamConnection=run.RenderStepped:Connect(function(dt)
			if not c.Parent then stopFreecam(ctx); return end
			local move=Vector3.zero; if uis:IsKeyDown(Enum.KeyCode.W) then move+=rotation.LookVector end; if uis:IsKeyDown(Enum.KeyCode.S) then move-=rotation.LookVector end; if uis:IsKeyDown(Enum.KeyCode.D) then move+=rotation.RightVector end; if uis:IsKeyDown(Enum.KeyCode.A) then move-=rotation.RightVector end; if uis:IsKeyDown(Enum.KeyCode.Space) then move+=Vector3.yAxis end; if uis:IsKeyDown(Enum.KeyCode.LeftControl) then move-=Vector3.yAxis end
			if move.Magnitude>0 then position+=move.Unit*36*math.min(dt,0.05) end; c.CFrame=CFrame.new(position)*rotation
		end)
		return result(ctx,true,"Free camera enabled. WASD + Space/Ctrl; run cameranoclip again or cameraclip to restore.")
	end)
	add("cameraclip","Camera","Stop free camera and restore the previous camera controller.",nil,function(ctx)
		stopFreecam(ctx); local p=localPlayer(ctx); if p then p.DevCameraOcclusionMode=Enum.DevCameraOcclusionMode.Zoom end; return result(ctx,true,"Camera controller restored.")
	end)
	add("cameramode","Camera","Set a supported Player camera mode.",{stringArg("mode")},function(ctx,a)
		local p=localPlayer(ctx); if not p then return result(ctx,false,"LocalPlayer unavailable.") end; local modes={classic=Enum.CameraMode.Classic,lockfirstperson=Enum.CameraMode.LockFirstPerson}; local v=modes[a[1]:lower()]; if not v then return result(ctx,false,"Mode must be classic or lockfirstperson.") end; if not savedCamera then savedCamera={Mode=p.CameraMode} end; p.CameraMode=v; return result(ctx,true,"Camera mode set to "..a[1]:lower()..".")
	end)
	add("camfov","Camera","Set current camera field of view.",{number("degrees",40,120)},function(ctx,a)
		local c=camera(ctx); if not c then return result(ctx,false,"CurrentCamera unavailable.") end; c.FieldOfView=a[1]; return result(ctx,true,"Camera FOV set to "..a[1]..".")
	end)
	add("camreset","Camera","Restore standard camera mode, occlusion and 70-degree FOV.",nil,function(ctx)
		stopFreecam(ctx); local p=localPlayer(ctx); local c=camera(ctx); if p then p.CameraMode=Enum.CameraMode.Classic; p.DevCameraOcclusionMode=Enum.DevCameraOcclusionMode.Zoom end; if c then c.FieldOfView=70 end; savedCamera=nil; return result(ctx,true,"Camera defaults restored.")
	end)
	add("camdistance","Camera","Set the local player's min/max zoom distance.",{number("studs",0.5,100)},function(ctx,a)
		local p=localPlayer(ctx); if not p then return result(ctx,false,"LocalPlayer unavailable.") end; p.CameraMinZoomDistance=a[1]; p.CameraMaxZoomDistance=a[1]; return result(ctx,true,"Camera zoom locked to "..a[1].." studs.")
	end)
	add("camfocus","Camera","Move the camera focus to a world position.",{number("x",-100000,100000),number("y",-100000,100000),number("z",-100000,100000)},function(ctx,a)
		local c=camera(ctx); if not c then return result(ctx,false,"CurrentCamera unavailable.") end; c.Focus=CFrame.new(a[1],a[2],a[3]); return result(ctx,true,"Camera focus updated; the active camera controller may override it.")
	end)
	add("cframefly","Movement","Toggle local CFrame flight using WASD, Space and Ctrl; client physics only.",nil,function(ctx)
		if flyConnection then stopFly(); return result(ctx,true,"CFrame flight stopped.") end
		local r=root(ctx); local run=services(ctx) and services(ctx):Get("RunService"); local uis=services(ctx) and services(ctx):Get("UserInputService"); local c=camera(ctx); local h=character(ctx) and character(ctx):FindFirstChildOfClass("Humanoid")
		if not r or not run or not uis or not c then return result(ctx,false,"Character root, RunService or input service unavailable.") end
		flySaved={Root=r}; flyConnection=run.RenderStepped:Connect(function(dt)
			if not r.Parent then stopFly(); return end
			local move=Vector3.zero; if uis:IsKeyDown(Enum.KeyCode.W) then move+=c.CFrame.LookVector end; if uis:IsKeyDown(Enum.KeyCode.S) then move-=c.CFrame.LookVector end; if uis:IsKeyDown(Enum.KeyCode.D) then move+=c.CFrame.RightVector end; if uis:IsKeyDown(Enum.KeyCode.A) then move-=c.CFrame.RightVector end; if uis:IsKeyDown(Enum.KeyCode.Space) then move+=Vector3.yAxis end; if uis:IsKeyDown(Enum.KeyCode.LeftControl) then move-=Vector3.yAxis end; if move.Magnitude==0 and h then move=h.MoveDirection; if h.Jump then move+=Vector3.yAxis end end
			if move.Magnitude>0 then r.CFrame=r.CFrame+move.Unit*flySpeed*math.min(dt,0.05) end; r.AssemblyLinearVelocity=Vector3.zero
		end)
		return result(ctx,true,"CFrame flight enabled. WASD + Space/Ctrl; run uncframefly to stop.")
	end)
	add("uncframefly","Movement","Stop CFrame flight and clear its local movement loop.",nil,function(ctx) stopFly(); return result(ctx,true,"CFrame flight stopped.") end)
	add("cframeflyspeed","Movement","Set CFrame flight speed.",{number("speed",1,250)},function(ctx,a) flySpeed=a[1]; return result(ctx,true,"CFrame flight speed set to "..flySpeed..".") end)
	local function moveAxis(name, label, vectorFn)
		add(name,"Movement","Move your local character by a bounded CFrame offset.",{number("studs",-500,500)},function(ctx,a)
			local r=root(ctx); if not r then return result(ctx,false,"Character root unavailable.") end; r.CFrame=r.CFrame+vectorFn(r)*a[1]; return result(ctx,true,"Local character moved "..label.." by "..a[1].." studs.")
		end)
	end
	moveAxis("cframeup","up",function() return Vector3.yAxis end); moveAxis("cframedown","down",function() return -Vector3.yAxis end); moveAxis("cframeforward","forward",function(r) return r.CFrame.LookVector end)
	add("vehicleinfo","Vehicle","Inspect the VehicleSeat occupied by your character.",nil,function(ctx)
		local seat,r=seatAndRoot(ctx); if not seat then return result(ctx,false,"You are not seated in a VehicleSeat.") end; return ctx.Result.Info(string.format("%s\nMaxSpeed: %s | Torque: %s | AssemblyRoot: %s",seat:GetFullName(),tostring(seat.MaxSpeed),tostring(seat.Torque),r and r:GetFullName() or "none"))
	end)
	add("vehicleupright","Vehicle","Upright the occupied vehicle locally.",nil,function(ctx)
		local seat,r=seatAndRoot(ctx); if not seat or not r then return result(ctx,false,"No occupied vehicle assembly found.") end; local pos=r.Position; r.CFrame=CFrame.new(pos)*CFrame.Angles(0,math.rad(r.Orientation.Y),0); r.AssemblyAngularVelocity=Vector3.zero; return result(ctx,true,"Vehicle upright request applied locally.")
	end)
	add("vehiclespeed","Vehicle","Set local VehicleSeat MaxSpeed where writable.",{number("speed",0,300)},function(ctx,a)
		local seat=seatAndRoot(ctx); if not seat then return result(ctx,false,"You are not in a vehicle.") end; local ok=pcall(function() seat.MaxSpeed=a[1] end); return result(ctx,ok,ok and "Local VehicleSeat MaxSpeed set; server may override." or "VehicleSeat MaxSpeed is not writable.")
	end)
	add("vehiclebrake","Vehicle","Apply a local braking impulse to the occupied vehicle assembly.",nil,function(ctx)
		local seat,r=seatAndRoot(ctx); if not seat or not r then return result(ctx,false,"You are not in a vehicle.") end; r.AssemblyLinearVelocity=Vector3.zero; r.AssemblyAngularVelocity=Vector3.zero; return result(ctx,true,"Local vehicle assembly velocity cleared.")
	end)
	add("vehicleboost","Vehicle","Apply a bounded local forward velocity impulse to your vehicle.",{number("amount",1,150)},function(ctx,a)
		local seat,r=seatAndRoot(ctx); if not seat or not r then return result(ctx,false,"You are not in a vehicle.") end; local impulse=r.CFrame.LookVector*a[1]; r.AssemblyLinearVelocity=r.AssemblyLinearVelocity+impulse; return result(ctx,true,"Local velocity impulse applied; server physics may override.")
	end)
	add("vehicleexit","Vehicle","Ask your Humanoid to exit the current vehicle seat.",nil,function(ctx)
		local c=character(ctx); local h=c and c:FindFirstChildOfClass("Humanoid"); if not h or not h.SeatPart then return result(ctx,false,"You are not seated.") end; h.Sit=false; h:ChangeState(Enum.HumanoidStateType.GettingUp); return result(ctx,true,"Vehicle exit requested.")
	end)
	add("vehiclereset","Vehicle","Clear local vehicle assembly velocity and angular velocity.",nil,function(ctx)
		local seat,r=seatAndRoot(ctx); if not seat or not r then return result(ctx,false,"You are not in a vehicle.") end; r.AssemblyLinearVelocity=Vector3.zero; r.AssemblyAngularVelocity=Vector3.zero; return result(ctx,true,"Vehicle local motion reset.")
	end)
	add("fps","Diagnostics","Show client frame rate when Stats is available.",nil,function(ctx)
		local stats=services(ctx) and services(ctx):Get("Stats"); if not stats then return result(ctx,false,"Stats service unavailable.") end; local ok,value=pcall(function() return stats.Workspace:GetRealPhysicsFPS() end); return ctx.Result.Info(ok and ("Physics FPS: "..string.format("%.1f",value)) or "FPS metric unavailable in this runtime.")
	end)
	add("ping","Diagnostics","Show network ping when Stats exposes the data.",nil,function(ctx)
		local stats=services(ctx) and services(ctx):Get("Stats"); if not stats then return result(ctx,false,"Stats service unavailable.") end; local ok,value=pcall(function() return stats.Network.ServerStatsItem["Data Ping"]:GetValueString() end); return ctx.Result.Info(ok and ("Network ping: "..tostring(value)) or "Ping metric unavailable in this runtime.")
	end)
	add("memory","Diagnostics","Show client memory usage when Stats exposes it.",nil,function(ctx)
		local stats=services(ctx) and services(ctx):Get("Stats"); if not stats then return result(ctx,false,"Stats service unavailable.") end; local ok,value=pcall(function() return stats:GetTotalMemoryUsageMb() end); return ctx.Result.Info(ok and string.format("Client memory: %.1f MB",value) or "Memory metric unavailable.")
	end)
	add("jobid","Server","Show the current server JobId.",nil,function(ctx) return ctx.Result.Info("JobId: "..tostring(game.JobId)) end)
	add("placeid","Server","Show the current PlaceId.",nil,function(ctx) return ctx.Result.Info("PlaceId: "..tostring(game.PlaceId)) end)
	add("gameid","Server","Show the current Universe/GameId.",nil,function(ctx) return ctx.Result.Info("GameId: "..tostring(game.GameId)) end)
	add("serverplayers","Server","Show player count and server capacity.",nil,function(ctx)
		local p=services(ctx) and services(ctx).Players; if not p then return result(ctx,false,"Players service unavailable.") end; return ctx.Result.Info(string.format("Players: %d / %d",#p:GetPlayers(),p.MaxPlayers))
	end)
	add("nearestplayer","Players","Find the nearest other player to your character.",nil,function(ctx)
		local r=root(ctx); local p=services(ctx) and services(ctx).Players; if not r or not p then return result(ctx,false,"Character or Players service unavailable.") end; local best,dist=nil,math.huge; for _,v in ipairs(p:GetPlayers()) do if v~=p.LocalPlayer and v.Character then local q=v.Character:FindFirstChild("HumanoidRootPart"); if q then local d=(q.Position-r.Position).Magnitude; if d<dist then best,dist=v,d end end end end; return ctx.Result.Info(best and string.format("Nearest: %s (@%s), %.1f studs",best.DisplayName,best.Name,dist) or "No other player with a root part found.")
	end)
	add("nearestpart","Workspace","Find the nearest non-character BasePart within 500 studs.",nil,function(ctx)
		local r=root(ctx); local w=workspaceOf(ctx); if not r or not w then return result(ctx,false,"Character or Workspace unavailable.") end; local best,dist=nil,500; for _,v in ipairs(w:GetDescendants()) do if v:IsA("BasePart") and not (character(ctx) and v:IsDescendantOf(character(ctx))) then local d=(v.Position-r.Position).Magnitude; if d<dist then best,dist=v,d end end end; return ctx.Result.Info(best and string.format("%s | %.1f studs",best:GetFullName(),dist) or "No part within 500 studs.")
	end)
	add("clearoutput","Diagnostics","Clear the in-hub Admin result history.",nil,function(ctx) ctx.ClearHistory(); return result(ctx,true,"Admin command history cleared.") end)
	add("assetstatus","Diagnostics","Show packaged asset resolver status and missing texture paths.",nil,function(ctx)
		local ok,s=pcall(AssetResolver.Status); if not ok then return ctx.Result.Info("Asset status unavailable.") end
		local lines={string.format("Custom asset API: %s | Resolved: %d | Missing: %d | Cache hits: %d",tostring(s.ApiAvailable),s.Resolved,s.Missing,s.CacheHits)}
		for _,path in ipairs(s.MissingPaths or {}) do lines[#lines+1]="Missing: "..path end
		return ctx.Result.Info(table.concat(lines,"\n"))
	end)
	add("restoreparts","Workspace","Restore locally changed part properties tracked by this Admin session.",nil,function(ctx)
		local restored=0
		for part,props in pairs(savedParts) do
			if part and part.Parent then
				for property,value in pairs(props) do pcall(function() part[property]=value end); restored+=1 end
				savedParts[part]=nil
			end
		end
		return result(ctx,true,"Restored "..restored.." saved local part property value(s).")
	end)
	add("partscan","Workspace","List up to 100 BaseParts within 100 studs of your character.",nil,function(ctx)
		local r=root(ctx); local w=workspaceOf(ctx); if not r or not w then return result(ctx,false,"Character or Workspace unavailable.") end; local rows={}; for _,v in ipairs(w:GetDescendants()) do if v:IsA("BasePart") and (v.Position-r.Position).Magnitude<=100 then rows[#rows+1]=string.format("%s (%.1f)",v:GetFullName(),(v.Position-r.Position).Magnitude); if #rows>=100 then break end end end; return ctx.Result.Info(#rows>0 and table.concat(rows,"\n") or "No BaseParts found within 100 studs.")
	end)
	D.Cleanup = function() stopFly(); stopFreecam(nil) end
	return D
end

return definitions
