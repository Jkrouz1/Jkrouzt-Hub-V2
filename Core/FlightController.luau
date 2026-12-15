-- Core/FlightController: scoped, camera-relative local flight with modern constraints and reversible humanoid state.
local ctx = ...
local FlightMath = ctx.Require("Core/FlightMath")
local Controller = {}
Controller.__index = Controller
function Controller.new(env)
	return setmetatable({ Env=env, Jk=env.Jkrouzt, Scope=env.Scope, Running=false, Speed=60, Responsiveness=7, Root=nil, Humanoid=nil, Rig=nil, Velocity=Vector3.zero, Vertical=0, TouchVertical=0, Connections={} }, Controller)
end
function Controller:_restore()
	local rig=self.Rig; self.Rig=nil; self.Root=nil; self.Humanoid=nil; self.Velocity=Vector3.zero
	if rig then
		for _,object in ipairs(rig.Objects or {}) do pcall(function() object:Destroy() end) end
		local humanoid=rig.Humanoid
		if humanoid and humanoid.Parent then
			pcall(function() humanoid.PlatformStand=rig.PlatformStand end)
			pcall(function() humanoid.AutoRotate=rig.AutoRotate end)
		end
	end
end
function Controller:_attach(character)
	if not self.Running or not character then return false end
	local humanoid=character:FindFirstChildOfClass("Humanoid")
	local root=character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or humanoid.Health<=0 then return false end
	if self.Rig and self.Rig.Root==root then return true end
	self:_restore()
	for _,name in ipairs({"JkrouztFlightAttachment","JkrouztFlightVelocity","JkrouztFlightOrientation"}) do
		local stale=root:FindFirstChild(name); if stale then stale:Destroy() end
	end
	local attachment=Instance.new("Attachment"); attachment.Name="JkrouztFlightAttachment"; attachment.Parent=root
	local velocity=Instance.new("LinearVelocity"); velocity.Name="JkrouztFlightVelocity"; velocity.Attachment0=attachment; velocity.RelativeTo=Enum.ActuatorRelativeTo.World; velocity.VectorVelocity=Vector3.zero; velocity.MaxForce=1000000; velocity.Parent=root
	local orientation=Instance.new("AlignOrientation"); orientation.Name="JkrouztFlightOrientation"; orientation.Attachment0=attachment; orientation.Mode=Enum.OrientationAlignmentMode.OneAttachment; orientation.Responsiveness=self.Responsiveness; orientation.MaxTorque=1000000; orientation.RigidityEnabled=false; orientation.Parent=root
	self.Rig={Root=root,Humanoid=humanoid,Attachment=attachment,Velocity=velocity,Orientation=orientation,Objects={velocity,orientation,attachment},PlatformStand=humanoid.PlatformStand,AutoRotate=humanoid.AutoRotate}
	self.Root=root; self.Humanoid=humanoid
	humanoid.PlatformStand=true; humanoid.AutoRotate=false
	return true
end
function Controller:_readSpeed()
	local value=tonumber(self.Jk.State:Get("settings.character.flightSpeed"))
	if not value or value~=value then value=60 end
	return math.clamp(value,10,300)
end
function Controller:_step(dt)
	if not self.Running then return end
	local player=self.Jk.Services.Players.LocalPlayer
	local character=player and player.Character
	if not self.Rig or not self.Root or not self.Root.Parent or not self.Humanoid or self.Humanoid.Health<=0 then
		self:_restore()
		if character then self:_attach(character) end
		return
	end
	local camera=self.Jk.Services.Workspace.CurrentCamera
	if not camera then self.Rig.Velocity.VectorVelocity=Vector3.zero; return end
	local humanoid=self.Humanoid
	local move=humanoid.MoveDirection
	local right=Vector3.new(camera.CFrame.RightVector.X,0,camera.CFrame.RightVector.Z)
	local look=Vector3.new(camera.CFrame.LookVector.X,0,camera.CFrame.LookVector.Z)
	if right.Magnitude>0 then right=right.Unit end
	if look.Magnitude>0 then look=look.Unit end
	local localX, localForward = move:Dot(right), move:Dot(look)
	local vertical=self.Vertical+self.TouchVertical
	local rightSpeed,forwardSpeed,upSpeed=FlightMath.Project(localX,localForward,camera.CFrame.LookVector.Y,vertical,self:_readSpeed())
	local desired=right*rightSpeed+look*forwardSpeed+Vector3.new(0,upSpeed,0)
	local responsive=tonumber(self.Jk.State:Get("settings.character.flightResponsiveness")) or self.Responsiveness
	responsive=math.clamp(responsive,2,20)
	self.Rig.Orientation.Responsiveness=responsive
	local alpha=FlightMath.Alpha(responsive,dt)
	self.Velocity=self.Velocity:Lerp(desired,alpha)
	self.Rig.Velocity.VectorVelocity=self.Velocity
	local lookVector=camera.CFrame.LookVector
	if lookVector.Magnitude>0.01 then self.Rig.Orientation.CFrame=CFrame.lookAt(Vector3.zero,lookVector.Unit) end
end
function Controller:_mountVerticalControls()
	local touch= self.Jk.Services.UserInputService.TouchEnabled
	if not touch then return end
	local cap=self.Jk.Capabilities and self.Jk.Capabilities:Get("Rendering")
	if not cap then return end
	local ok,parent=cap:Invoke("GetGuiParent"); if not ok or not parent then return end
	local gui=Instance.new("ScreenGui"); gui.Name="JkrouztFlightTouch"; gui.ResetOnSpawn=false; gui.IgnoreGuiInset=true; gui.DisplayOrder=141; gui.Parent=parent
	self.Scope:OnCleanup(function() gui:Destroy() end)
	local function control(name,text,x,value)
		local button=Instance.new("TextButton"); button.Name=name; button.Text=text; button.TextSize=13; button.TextColor3=Color3.new(1,1,1); button.BackgroundColor3=Color3.fromRGB(40,48,62); button.BackgroundTransparency=0.18; button.BorderSizePixel=0; button.Size=UDim2.fromOffset(58,48); button.Position=UDim2.new(1,x,1,-130); button.Active=true; button.Parent=gui
		local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,10); corner.Parent=button
		local function set(valueNow) self.TouchVertical=valueNow end
		self.Scope:Connect(button.InputBegan,function(io) if io.UserInputType==Enum.UserInputType.Touch or io.UserInputType==Enum.UserInputType.MouseButton1 then set(value) end end)
		self.Scope:Connect(button.InputEnded,function(io) if io.UserInputType==Enum.UserInputType.Touch or io.UserInputType==Enum.UserInputType.MouseButton1 then set(0) end end)
	end
	control("FlyUp","UP",-138,1); control("FlyDown","DOWN",-72,-1)
end
function Controller:Start()
	if self.Running then return true end
	local player=self.Jk.Services.Players.LocalPlayer
	if not player then return false,"LocalPlayer unavailable" end
	self.Running=true
	local input=self.Jk.Services.UserInputService
	if input then
		self.Scope:Connect(input.InputBegan,function(io,processed)
			if processed or self.Jk.KeybindCaptureActive or input:GetFocusedTextBox() then return end
			if io.KeyCode==Enum.KeyCode.Space then self.Vertical=1 elseif io.KeyCode==Enum.KeyCode.LeftControl or io.KeyCode==Enum.KeyCode.RightControl then self.Vertical=-1 end
		end)
		self.Scope:Connect(input.InputEnded,function(io)
			if io.KeyCode==Enum.KeyCode.Space or io.KeyCode==Enum.KeyCode.LeftControl or io.KeyCode==Enum.KeyCode.RightControl then self.Vertical=0 end
		end)
		self.Scope:Connect(input.WindowFocusReleased,function() self.Vertical=0; self.TouchVertical=0 end)
	end
	self.Scope:Connect(player.CharacterAdded,function(character) self:_attach(character) end)
	self.Scope:Connect(player.CharacterRemoving,function() self:_restore() end)
	self.Scope:Connect(self.Jk.Services.RunService.Heartbeat,function(dt)
		local ok,err=pcall(function() self:_step(dt) end)
		if not ok then
			self.Jk.Log:Warn("Flight","controller stopped after movement error: %s",tostring(err)); self:Stop()
			task.defer(function() local info=self.Jk.Modules and self.Jk.Modules:Describe("Flight"); if info and info.Enabled then self.Jk.Modules:SetEnabled("Flight",false) end end)
		end
	end)
	self.Scope:OnCleanup(function() self:Stop() end)
	self:_attach(player.Character)
	self:_mountVerticalControls()
	return true
end
function Controller:Stop()
	if not self.Running and not self.Rig then return false end
	self.Running=false; self.Vertical=0; self.TouchVertical=0; self:_restore(); return true
end
function Controller:Toggle()
	if self.Running then self:Stop(); return false end
	local ok,err=self:Start(); return ok,err
end
function Controller:SetSpeed(speed)
	speed=tonumber(speed); if not speed or speed~=speed then return false,"speed must be numeric" end
	self.Speed=math.clamp(speed,10,300)
	self.Jk.State:Set("settings.character.flightSpeed",self.Speed)
	return true,self.Speed
end
function Controller:GetSpeed() return self:_readSpeed() end
function Controller:IsRunning() return self.Running end
return Controller
