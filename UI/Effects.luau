-- UI/Effects: small, restrained visual accents built on the packaged assets (Assets/UI/Effects, Assets/UI/Panels).
-- Every helper degrades to a plain property change when the executor has no asset API or reduced motion is on,
-- keeps at most one tween per target, and is torn down through the scope that owns it.
local ctx = ...
local AssetResolver = ctx.Require("UI/AssetResolver")
local Components = ctx.Require("UI/Components")

local Effects = {}

-- Reduced motion: honours the Roblox accessibility setting when the engine exposes it (probed defensively; the
-- property name is not guaranteed on every client) and an optional persisted override settings.ui.reduceMotion.
function Effects.Reduced(jk)
	local state = jk and jk.State
	local override = state and state:Get("settings.ui.reduceMotion")
	if type(override) == "boolean" then return override end
	local ok, value = pcall(function()
		return UserSettings():GetService("UserGameSettings").ReducedMotion
	end)
	if ok and value == true then return true end
	return false
end

-- Plays a tween (or applies the properties immediately) and returns a cancel function.
local function play(instance, duration, properties, reduced)
	if reduced or not instance or not instance.Parent then
		if instance then pcall(function() for key, value in pairs(properties) do instance[key] = value end end) end
		return function() end
	end
	local animation = Components.Tween(instance, duration, properties)
	return function() pcall(function() animation:Cancel() end) end
end
Effects.Play = play

-- Soft blue glow behind a control (focus accent). The target must use the default top-left AnchorPoint.
-- Options: Stroke/StrokeRest/StrokeActive (also emphasise a UIStroke), Pad (extra px around the target),
-- Rest/Active (ImageTransparency), Reduced (function returning boolean, evaluated per change).
-- Returns { Set(active), Destroy() }. The glow is a sibling of the target, so layout is never affected.
function Effects.FocusGlow(target, scope, options)
	options = options or {}
	local pad = options.Pad or 18
	local rest, active = options.Rest or 1, options.Active or 0.45
	local stroke = options.Stroke
	local strokeRest, strokeActive = options.StrokeRest, options.StrokeActive
	local position, size = target.Position, target.Size
	local glow = Components.New("ImageLabel", {
		Name = "FocusGlow", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Stretch, Active = false, Selectable = false, ZIndex = 0, Visible = false,
		Position = UDim2.new(position.X.Scale, position.X.Offset - pad, position.Y.Scale, position.Y.Offset - pad),
		Size = UDim2.new(size.X.Scale, size.X.Offset + pad * 2, size.Y.Scale, size.Y.Offset + pad * 2),
		Parent = target.Parent,
	})
	local hasAsset = AssetResolver.Apply(glow, "UI/Effects/glow-blue.png", 1)
	glow.Visible = hasAsset
	local cancelGlow, cancelStroke = function() end, function() end
	local controller = {}
	function controller.Set(isActive)
		cancelGlow()
		cancelStroke()
		local reduced = options.Reduced and options.Reduced() or false
		if hasAsset and glow.Parent then
			cancelGlow = play(glow, 0.14, { ImageTransparency = isActive and active or rest }, reduced)
		end
		if stroke and stroke.Parent and strokeRest ~= nil and strokeActive ~= nil then
			cancelStroke = play(stroke, 0.14, { Transparency = isActive and strokeActive or strokeRest }, reduced)
		end
	end
	function controller.Destroy()
		cancelGlow()
		cancelStroke()
		pcall(function() glow:Destroy() end)
	end
	if scope and scope.OnCleanup then scope:OnCleanup(controller.Destroy) end
	return controller
end

-- Thin divider using the packaged panel-divider texture; falls back to a plain 1px line.
function Effects.Divider(parent, props)
	props = props or {}
	local position = props.Position or UDim2.new()
	local size = props.Size or UDim2.new(1, 0, 0, 6)
	local image = Components.New("ImageLabel", {
		Name = props.Name or "Divider", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = props.Transparency or 0.35,
		ScaleType = Enum.ScaleType.Stretch, Active = false, Selectable = false, Position = position,
		Size = size, ZIndex = props.ZIndex or 1, Parent = parent,
	})
	if AssetResolver.Apply(image, "UI/Panels/panel-divider.png", props.Transparency or 0.35) then return image end
	image:Destroy()
	return Components.Line(parent, {
		Name = props.Name or "Divider", Position = UDim2.new(position.X.Scale, position.X.Offset, position.Y.Scale, position.Y.Offset + math.floor(size.Y.Offset / 2)),
		Size = UDim2.new(size.X.Scale, size.X.Offset, 0, 1), Color = props.Color, Transparency = 0.6,
	})
end

-- Subtle header backdrop from the packaged panel-title texture. Returns the ImageLabel, or nil when unavailable.
function Effects.TitleBackdrop(parent, props)
	props = props or {}
	local image = Components.New("ImageLabel", {
		Name = "TitleBackdrop", BackgroundTransparency = 1, BorderSizePixel = 0, Image = "", ImageTransparency = props.Transparency or 0.82,
		ScaleType = Enum.ScaleType.Stretch, Active = false, Selectable = false, Position = props.Position or UDim2.new(),
		Size = props.Size or UDim2.new(1, 0, 0, 40), ZIndex = props.ZIndex or 0, Parent = parent,
	})
	if AssetResolver.Apply(image, "UI/Panels/panel-title.png", props.Transparency or 0.82) then return image end
	image:Destroy()
	return nil
end

-- Brief outline pulse on a UIStroke for result feedback. Only one pulse runs per call site because the caller keeps
-- the returned cancel function and invokes it before starting another. With reduced motion the colour changes
-- without any flash.
function Effects.PulseStroke(stroke, color, restTransparency, reduced)
	if not stroke or not stroke.Parent then return function() end end
	stroke.Color = color
	if reduced then
		stroke.Transparency = restTransparency
		return function() end
	end
	stroke.Transparency = 0.1
	return play(stroke, 0.45, { Transparency = restTransparency }, false)
end

return Effects
