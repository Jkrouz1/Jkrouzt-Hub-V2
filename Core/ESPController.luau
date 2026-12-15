-- Core/ESPController: unified client-side ESP overlay for local testing. One feature, one set of independent visual options.
--   * Player tracking (per-player watchers; R6/R15; respawn, join/leave, partial characters) and entity tracking (Models or
--     BaseParts discovered through the shared selector semantics in Core/EntityTargets) have separate lifecycles but share one
--     record format, one renderer and one configuration.
--   * Entities never need a Humanoid. Health is shown only when Core/ESPSubject finds a valid health source.
--   * Visual objects are created once per tracked subject (bones lazily) and destroyed with it; the per-frame step only moves them.
--   * One bounded 12 Hz updater, a hard cap on tracked entities, a global highlight budget, everything owned by one Scope.
local ctx=...
local Scope=ctx.Require("Core/Lifecycle").Scope
local ESPSettings=ctx.Require("Core/ESPSettings")
local Subject=ctx.Require("Core/ESPSubject")
local Targets=ctx.Require("Core/EntityTargets")
local Tracker=ctx.Require("Core/EntityTracker")
local ESP = {}
ESP.UPDATE_HZ=12
ESP.RESCAN_SECONDS=3 -- reconciliation backstop; DescendantAdded/Removing handle the common case immediately
ESP.MAX_HIGHLIGHTS=30 -- the engine renders at most 31 Highlights; nearest subjects get them first
local bones = {
	{"Head","UpperTorso"},{"Head","Torso"},{"UpperTorso","LowerTorso"},{"UpperTorso","Torso"},
	{"UpperTorso","LeftUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"LeftLowerArm","LeftHand"},
	{"UpperTorso","RightUpperArm"},{"RightUpperArm","RightLowerArm"},{"RightLowerArm","RightHand"},
	{"LowerTorso","LeftUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"LeftLowerLeg","LeftFoot"},
	{"LowerTorso","RightUpperLeg"},{"RightUpperLeg","RightLowerLeg"},{"RightLowerLeg","RightFoot"},
	{"Torso","Left Arm"},{"Torso","Right Arm"},{"Torso","Left Leg"},{"Torso","Right Leg"},
}
ESP.Bones=bones
local function hexColor(hex, fallback)
	if type(hex)~="string" then return fallback end
	local h=hex:gsub("#",""); if #h~=6 or not h:match("^%x%x%x%x%x%x$") then return fallback end
	return Color3.fromRGB(tonumber(h:sub(1,2),16),tonumber(h:sub(3,4),16),tonumber(h:sub(5,6),16))
end
local function createLine(parent,name,color,transparency,z)
	local f=Instance.new("Frame"); f.Name=name; f.AnchorPoint=Vector2.new(0.5,0.5); f.Size=UDim2.fromOffset(0,2); f.BorderSizePixel=0; f.BackgroundColor3=color; f.BackgroundTransparency=transparency; f.Visible=false; f.Active=false; f.ZIndex=z; f.Parent=parent
	return f
end
local function setLine(line,x1,y1,x2,y2)
	local dx,dy=x2-x1,y2-y1; line.Position=UDim2.fromOffset((x1+x2)/2,(y1+y2)/2); line.Size=UDim2.fromOffset(math.sqrt(dx*dx+dy*dy),line.Size.Y.Offset); line.Rotation=math.deg(math.atan2(dy,dx)); line.Visible=true
end
local function healthColor(ratio)
	return ratio>0.55 and Color3.fromRGB(86,220,130) or (ratio>0.25 and Color3.fromRGB(245,190,70) or Color3.fromRGB(238,90,95))
end

function ESP.new(env)
	local jk,scope=env.Jkrouzt,env.Scope
	local self={Jk=jk,Scope=scope,Records={},Watchers={},Config=ESPSettings.Read(function() return nil end),Accumulator=0,RescanClock=0,Alive=true,Highlights=0}
	local players=jk.Services.Players; local workspace=jk.Services.Workspace
	local cap=jk.Capabilities:Get("Rendering")
	local ok,parent=cap:Invoke("GetGuiParent"); if not ok or not parent then error("ESP needs an available local GUI parent",0) end
	local gui=Instance.new("ScreenGui"); gui.Name="JkrouztESPOverlay"; gui.ResetOnSpawn=false; gui.IgnoreGuiInset=true; gui.DisplayOrder=136; gui.Parent=parent
	self.Gui=gui
	local playerColor,entityColor=Color3.fromRGB(116,159,255),Color3.fromRGB(255,180,84)

	-- ------------------------------------------------------------------ configuration
	local tracker -- forward declaration (entity tracker)
	local lastTargetKey
	local function entitySelectors()
		local cfg=self.Config
		if not cfg.Entities then return {} end
		local list=Targets.ParseList(cfg.EntityNames)
		if cfg.EntityUseHitbox then
			local hitbox=Targets.Parse(jk.State:Get("settings.character.hitboxTarget"))
			if hitbox then
				local seen=false
				for _,selector in ipairs(list) do if selector.Key==hitbox.Key then seen=true end end
				if not seen and #list<Targets.MAX_SELECTORS then list[#list+1]=hitbox end
			end
		end
		return list
	end
	local syncPlayers
	local function syncTargets(force)
		if not tracker then return end
		local selectors=entitySelectors(); local keys={}
		for _,selector in ipairs(selectors) do keys[#keys+1]=selector.Key end
		local key=table.concat(keys,"\n").."|"..self.Config.EntityMatch
		if force or key~=lastTargetKey then lastTargetKey=key; tracker:SetTargets(selectors,self.Config.EntityMatch) end
	end
	local function readConfig()
		local before=self.Config
		self.Config=ESPSettings.Read(function(path) return jk.State:Get(path) end)
		playerColor=hexColor(self.Config.Color,playerColor); entityColor=hexColor(self.Config.EntityColor,entityColor)
		if syncPlayers and before.Players~=self.Config.Players then syncPlayers() end
		syncTargets(false)
	end

	-- one-time migration of the retired Simple/Advanced mode (see ESPSettings.MigrateLegacy)
	do
		local legacy=jk.State:Get(ESPSettings.BASE..".mode")
		local patch=ESPSettings.MigrateLegacy(legacy,function(path) return jk.State:Get(path) end)
		if patch then
			for sub,value in pairs(patch) do
				if sub=="mode" then jk.State:Set(ESPSettings.BASE..".mode",nil) else jk.State:Set(ESPSettings.BASE.."."..sub,value) end
			end
		end
	end

	-- ------------------------------------------------------------------ records (shared by players and entities)
	local function clearRecord(record)
		if record.Dead then return end
		record.Dead=true
		if record.Scope then record.Scope:Destroy() end
		for _,instance in ipairs(record.Instances) do pcall(function() instance:Destroy() end) end
		self.Records[record.Target]=nil
	end
	local function newRecord(kind,target,label,player)
		local old=self.Records[target]; if old then clearRecord(old) end
		local record={Kind=kind,Target=target,Player=player,Label=label,Instances={},Lines=nil,Dead=false}
		self.Records[target]=record
		local billboard=Instance.new("BillboardGui"); billboard.Name="ESPInfo"; billboard.Size=UDim2.fromOffset(180,54); billboard.StudsOffset=Vector3.new(0,2.8,0); billboard.AlwaysOnTop=true; billboard.MaxDistance=3000; billboard.Enabled=false; billboard.Parent=parent
		local panel=Instance.new("Frame"); panel.Name="Panel"; panel.AnchorPoint=Vector2.new(0.5,1); panel.Position=UDim2.new(0.5,0,1,0); panel.Size=UDim2.new(1,0,1,0); panel.BackgroundColor3=Color3.fromRGB(15,18,24); panel.BackgroundTransparency=0.24; panel.BorderSizePixel=0; panel.Parent=billboard
		local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,5); corner.Parent=panel
		local panelStroke=Instance.new("UIStroke"); panelStroke.Thickness=1; panelStroke.Parent=panel
		local name=Instance.new("TextLabel"); name.Name="Name"; name.BackgroundTransparency=1; name.Size=UDim2.new(1,-8,0,19); name.Position=UDim2.fromOffset(4,1); name.Font=Enum.Font.GothamBold; name.TextSize=12; name.TextColor3=Color3.new(1,1,1); name.TextTruncate=Enum.TextTruncate.AtEnd; name.Parent=panel
		local healthBack=Instance.new("Frame"); healthBack.Name="HealthBack"; healthBack.Position=UDim2.fromOffset(5,24); healthBack.Size=UDim2.new(1,-10,0,5); healthBack.BackgroundColor3=Color3.fromRGB(35,39,48); healthBack.BorderSizePixel=0; healthBack.Parent=panel
		local healthFill=Instance.new("Frame"); healthFill.Name="Health"; healthFill.Size=UDim2.fromScale(1,1); healthFill.BackgroundColor3=Color3.fromRGB(90,220,130); healthFill.BorderSizePixel=0; healthFill.Parent=healthBack
		local details=Instance.new("TextLabel"); details.Name="Details"; details.BackgroundTransparency=1; details.Position=UDim2.fromOffset(4,31); details.Size=UDim2.new(1,-8,0,18); details.Font=Enum.Font.Gotham; details.TextSize=10; details.TextColor3=Color3.fromRGB(220,225,235); details.TextTruncate=Enum.TextTruncate.AtEnd; details.Parent=panel
		record.Billboard=billboard; record.NameLabel=name; record.HealthBack=healthBack; record.HealthFill=healthFill; record.Details=details; record.PanelStroke=panelStroke
		record.Instances[#record.Instances+1]=billboard
		local highlight=Instance.new("Highlight"); highlight.Name="ESPHighlight"; highlight.Adornee=target; highlight.FillTransparency=0.85; highlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop; highlight.Enabled=false
		-- Players keep the established placement (inside the character, destroyed with it). Entities are never touched: the
		-- highlight lives under the camera, the same place Hitbox's selection highlight uses.
		highlight.Parent=(kind=="player") and target or (workspace.CurrentCamera or workspace)
		record.Highlight=highlight; record.Instances[#record.Instances+1]=highlight
		local box=Instance.new("Frame"); box.Name="ESPBox"; box.BackgroundTransparency=1; box.BorderSizePixel=0; box.Visible=false; box.Parent=gui
		local stroke=Instance.new("UIStroke"); stroke.Thickness=1.5; stroke.Parent=box
		record.Box=box; record.BoxStroke=stroke; record.Instances[#record.Instances+1]=box
		record.Tracer=createLine(gui,"ESPTracer",playerColor,0.12,137); record.Instances[#record.Instances+1]=record.Tracer
		record.Arrow={createLine(gui,"ESPArrow",playerColor,0.08,138),createLine(gui,"ESPArrow",playerColor,0.08,138),createLine(gui,"ESPArrow",playerColor,0.08,138)}
		for _,line in ipairs(record.Arrow) do record.Instances[#record.Instances+1]=line end
		return record
	end
	local function ensureBones(record) -- skeleton lines are created only when Skeleton is actually used on a Model
		if record.Lines then return record.Lines end
		record.Lines={}
		for index=1,#bones do record.Lines[index]=createLine(gui,"ESPBone",playerColor,0.18,137); record.Instances[#record.Instances+1]=record.Lines[index] end
		return record.Lines
	end

	-- ------------------------------------------------------------------ player tracking
	local function attachPlayer(player,character)
		if player==players.LocalPlayer or not character or not self.Alive or not self.Config.Players then return end
		local record=newRecord("player",character,player.DisplayName,player)
		record.Scope=Scope.new("ESP/"..player.Name,jk.Log)
	end
	local function trackPlayer(player)
		if player==players.LocalPlayer or self.Watchers[player] then return end
		local watcher=Scope.new("ESPPlayer/"..player.Name,jk.Log); self.Watchers[player]=watcher
		watcher:Connect(player.CharacterAdded,function(character) if self.Watchers[player]==watcher then attachPlayer(player,character) end end)
		watcher:Connect(player.CharacterRemoving,function(character)
			local current=self.Records[character]; if current and current.Player==player then clearRecord(current) end
		end)
		if player.Character then attachPlayer(player,player.Character) end
	end
	local function untrackPlayer(player)
		local watcher=self.Watchers[player]; if watcher then watcher:Destroy(); self.Watchers[player]=nil end
		for target,record in pairs(table.clone(self.Records)) do if record.Player==player then clearRecord(record) end end
	end
	syncPlayers=function()
		if self.Config.Players then
			for _,player in ipairs(players:GetPlayers()) do trackPlayer(player) end
		else
			for player in pairs(table.clone(self.Watchers)) do untrackPlayer(player) end
		end
	end

	-- ------------------------------------------------------------------ entity tracking
	local function eligibleEntity(instance)
		if instance:IsA("Terrain") then return false end
		local camera=workspace.CurrentCamera
		if camera and instance:IsDescendantOf(camera) then return false end
		local mine=players.LocalPlayer and players.LocalPlayer.Character
		if mine and (instance==mine or instance:IsDescendantOf(mine)) then return false end
		return true
	end
	tracker=Tracker.new({
		Root=workspace,Players=players,Eligible=eligibleEntity,
		OnAdd=function(instance) newRecord("entity",instance,instance.Name,nil) end,
		OnRemove=function(instance) local record=self.Records[instance]; if record then clearRecord(record) end end,
	})
	self.Tracker=tracker
	scope:Connect(workspace.DescendantAdded,function(instance)
		if self.Config.Entities and tracker._selectors[1] then tracker:Consider(instance) end
	end)
	scope:Connect(workspace.DescendantRemoving,function(instance)
		if tracker.Tracked[instance] then tracker:Drop(instance) end
	end)

	scope:Connect(players.PlayerAdded,function(player) if self.Config.Players then trackPlayer(player) end end)
	scope:Connect(players.PlayerRemoving,untrackPlayer)
	scope:OnCleanup(function()
		self.Alive=false
		tracker:Clear()
		for player in pairs(table.clone(self.Watchers)) do untrackPlayer(player) end
		for _,record in pairs(table.clone(self.Records)) do clearRecord(record) end
		gui:Destroy()
	end)
	scope:OnCleanup(jk.State:Subscribe(ESPSettings.BASE,readConfig))
	scope:OnCleanup(jk.State:Subscribe("settings.character.hitboxTarget",function() if self.Config.EntityUseHitbox then syncTargets(false) end end))
	readConfig(); syncPlayers(); syncTargets(true)

	-- ------------------------------------------------------------------ rendering
	local function projected(camera,point)
		local v,visible=camera:WorldToViewportPoint(point); return v.X,v.Y,v.Z,visible
	end
	local function hideRecord(record)
		record.Billboard.Enabled=false; record.Highlight.Enabled=false; record.Tracer.Visible=false; record.Box.Visible=false
		if record.Lines then for _,line in ipairs(record.Lines) do line.Visible=false end end
		for _,line in ipairs(record.Arrow) do line.Visible=false end
	end
	local function boundingBox(target)
		if target:IsA("BasePart") then return target.CFrame,target.Size end
		local ok,cf,size=pcall(function() return target:GetBoundingBox() end)
		if ok then return cf,size end
	end
	local function renderRecord(record,cfg,camera,viewport,centerX,centerY,candidates)
		local target=record.Target
		if not target.Parent then clearRecord(record); return end
		local root=record.Root
		if not root or not root.Parent then root=Subject.RootOf(target); record.Root=root end
		if not root then hideRecord(record); return end -- incomplete model: nothing to anchor on yet
		local isPlayer=record.Kind=="player"
		local color=isPlayer and playerColor or entityColor
		local health=(isPlayer or cfg.Health) and Subject.HealthOf(target) or nil
		local distance=(camera.CFrame.Position-root.Position).Magnitude
		local localPlayer=players.LocalPlayer
		local teamOk=true
		if isPlayer and cfg.TeamFilter and localPlayer and localPlayer.Team and record.Player and record.Player.Team==localPlayer.Team then teamOk=false end
		local visible=distance<=cfg.Range and Subject.IsAlive(health) and teamOk
		if not visible then hideRecord(record); return end
		-- label panel
		local ratio=Subject.Ratio(health)
		local detail={}
		if cfg.Health and health then
			detail[#detail+1]=health.Max and string.format("%d/%d HP",math.floor(health.Value+0.5),math.floor(health.Max+0.5)) or string.format("%d HP",math.floor(health.Value+0.5))
		end
		if cfg.Distance then detail[#detail+1]=string.format("%dm",math.floor(distance+0.5)) end
		if cfg.Team and isPlayer then detail[#detail+1]=record.Player and record.Player.Team and record.Player.Team.Name or "No team" end
		if cfg.EntityInfo and not isPlayer then detail[#detail+1]=target.ClassName end
		local panelWanted=cfg.Names or #detail>0 or (cfg.Health and ratio~=nil)
		if record.Billboard.Adornee~=root then record.Billboard.Adornee=root end
		record.Billboard.Enabled=panelWanted
		record.NameLabel.Visible=cfg.Names; record.NameLabel.Text=record.Label or target.Name; record.NameLabel.TextColor3=color
		record.PanelStroke.Color=color; record.PanelStroke.Transparency=cfg.Transparency
		record.HealthBack.Visible=cfg.Health and ratio~=nil
		if ratio then record.HealthFill.Size=UDim2.new(ratio,0,1,0); record.HealthFill.BackgroundColor3=healthColor(ratio) end
		record.Details.Visible=#detail>0; record.Details.Text=table.concat(detail,"  ·  ")
		-- highlight outline (budgeted globally, nearest first)
		record.Highlight.FillColor=color; record.Highlight.OutlineColor=color; record.Highlight.OutlineTransparency=cfg.Transparency
		if cfg.Highlight then candidates[#candidates+1]={Record=record,Distance=distance} else record.Highlight.Enabled=false end
		-- projected overlays
		record.Tracer.Visible=false; record.Box.Visible=false; for _,line in ipairs(record.Arrow) do line.Visible=false end
		if record.Lines then for _,line in ipairs(record.Lines) do line.Visible=false end end
		local rx,ry,rz,onScreen=projected(camera,root.Position)
		if cfg.Tracers and rz>0 and onScreen then record.Tracer.BackgroundColor3=color; setLine(record.Tracer,centerX,centerY,rx,ry) end
		if cfg.Boxes then
			local cf,size=boundingBox(target)
			if cf and size then
				if not record.BoxSize or (record.BoxSize-size).Magnitude>0.05 then
					record.BoxSize=size; record.BoxOffsets={}
					for bits=0,7 do record.BoxOffsets[bits+1]=Vector3.new((bits%2==0 and -1 or 1)*size.X/2,(math.floor(bits/2)%2==0 and -1 or 1)*size.Y/2,(math.floor(bits/4)%2==0 and -1 or 1)*size.Z/2) end
				end
				local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge; local any=false
				for bits=0,7 do
					local x,y,z=projected(camera,cf:PointToWorldSpace(record.BoxOffsets[bits+1])); if z>0 then any=true; minX=math.min(minX,x); maxX=math.max(maxX,x); minY=math.min(minY,y); maxY=math.max(maxY,y) end
				end
				if any then record.Box.Visible=true; record.Box.Position=UDim2.fromOffset(minX,minY); record.Box.Size=UDim2.fromOffset(math.max(2,maxX-minX),math.max(2,maxY-minY)); record.BoxStroke.Color=color; record.BoxStroke.Transparency=cfg.Transparency end
			end
		end
		if cfg.Skeleton and target:IsA("Model") then
			local lines=ensureBones(record)
			for index,pair in ipairs(bones) do
				local a,b=target:FindFirstChild(pair[1]),target:FindFirstChild(pair[2]); local line=lines[index]
				if a and b and a:IsA("BasePart") and b:IsA("BasePart") then
					local ax,ay,az=projected(camera,a.Position); local bx,by,bz=projected(camera,b.Position)
					if az>0 and bz>0 then line.BackgroundColor3=color; setLine(line,ax,ay,bx,by) end
				end
			end
		end
		if cfg.Offscreen and (rz<=0 or not onScreen) then
			local dx,dy=rx-centerX,ry-centerY; if rz<=0 then dx,dy=-dx,-dy end
			local mag=math.max(1,math.sqrt(dx*dx+dy*dy)); dx,dy=dx/mag,dy/mag
			local x=centerX+dx*(viewport.X*0.42); local y=centerY*0.5+dy*(viewport.Y*0.38)
			local backX,backY=x-dx*10,y-dy*10; local perpX,perpY=-dy*5,dx*5
			for _,line in ipairs(record.Arrow) do line.BackgroundColor3=color end
			setLine(record.Arrow[1],x,y,backX+perpX,backY+perpY); setLine(record.Arrow[2],x,y,backX-perpX,backY-perpY); setLine(record.Arrow[3],backX+perpX,backY+perpY,backX-perpX,backY-perpY)
		end
	end
	local function update(dt)
		self.Accumulator=self.Accumulator+dt; if self.Accumulator<1/ESP.UPDATE_HZ then return end
		local elapsed=self.Accumulator; self.Accumulator=0
		if self.Config.Entities and tracker._selectors[1] then
			self.RescanClock=self.RescanClock+elapsed
			if self.RescanClock>=ESP.RESCAN_SECONDS then self.RescanClock=0; pcall(tracker.Rescan,tracker) end
		end
		local camera=workspace.CurrentCamera; if not camera then return end
		local cfg=self.Config; local viewport=camera.ViewportSize; local centerX,centerY=viewport.X/2,viewport.Y
		local candidates={}
		for _,record in pairs(table.clone(self.Records)) do
			if not record.Dead then renderRecord(record,cfg,camera,viewport,centerX,centerY,candidates) end
		end
		table.sort(candidates,function(a,b) return a.Distance<b.Distance end)
		for index,item in ipairs(candidates) do item.Record.Highlight.Enabled=index<=ESP.MAX_HIGHLIGHTS end
		self.Highlights=math.min(#candidates,ESP.MAX_HIGHLIGHTS)
	end
	self.Update=update
	scope:Connect(jk.Services.RunService.Heartbeat,update)
	return self
end
return ESP
