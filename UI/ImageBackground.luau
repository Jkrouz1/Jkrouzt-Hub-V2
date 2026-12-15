-- UI/ImageBackground: static image-backed background using packaged PNGs or an executor-local custom image.
-- It is a static visual: no private animation loop, and the shared EffectManager controls visibility/policy.
local ctx = ...
local Components = ctx.Require("UI/Components")
local EffectManager = ctx.Require("UI/EffectManager")
local Policy = ctx.Require("Core/EffectPolicy")
local Assets = ctx.Require("UI/AssetResolver")

local ImageBackground = {}
local BUILT_INS = {
	["Main"] = "UI/Backgrounds/bg-main.png",
	["Gradient"] = "UI/Backgrounds/bg-gradient.png",
	["Grid"] = "UI/Backgrounds/bg-grid.png",
	["Mesh"] = "UI/Backgrounds/bg-mesh.png",
	["Particles"] = "UI/Backgrounds/bg-particles.png",
}
local FITS = { Cover = Enum.ScaleType.Crop, Fit = Enum.ScaleType.Fit, Stretch = Enum.ScaleType.Stretch, Tile = Enum.ScaleType.Tile }

local function onScreen(gui)
	local node = gui
	while node do
		if node:IsA("GuiObject") and not node.Visible then return false end
		if node:IsA("LayerCollector") and (not node.Enabled or not node.Parent) then return false end
		node = node.Parent
	end
	return true
end

function ImageBackground.Mount(parent, jk, theme, scope, options)
	options = options or {}
	local zIndex = options.ZIndex or 1
	local state = jk.State
	local canvas = Components.New("Frame", {
		Name = "ImageBackgroundCanvas",
		BackgroundColor3 = theme.Background or theme.Surface,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		ClipsDescendants = true,
		Visible = false,
		Active = false,
		ZIndex = zIndex,
		Parent = parent,
	})
	local image = Components.New("ImageLabel", {
		Name = "BackgroundImage",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		Image = "",
		ImageTransparency = 0,
		ScaleType = Enum.ScaleType.Crop,
		Active = false,
		ZIndex = zIndex,
		Parent = canvas,
	})
	local overlay = Components.New("Frame", {
		Name = "ImageBackgroundOverlay",
		BackgroundColor3 = theme.Background or theme.Surface,
		BackgroundTransparency = 0.42,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, 0),
		Active = false,
		ZIndex = zIndex + 1,
		Parent = canvas,
	})

	local function refreshImage()
		local assetKey = state:Get("settings.ui.effects.imageAsset")
		if type(assetKey) ~= "string" or (assetKey ~= "Custom" and BUILT_INS[assetKey] == nil) then assetKey = "Main" end
		local uri
		if assetKey == "Custom" then
			uri = Assets.ResolveCustom(state:Get("settings.ui.effects.imageCustomPath"))
			if not uri then
				local fallback = Assets.Resolve(BUILT_INS.Main)
				uri = fallback
				if jk.Log and jk.Log.Warn then
					jk.Log:Warn("ImageBackground", "custom image could not be resolved; showing the built-in Main image")
				end
			end
		else
			uri = Assets.Resolve(BUILT_INS[assetKey])
		end
		image.Image = uri or ""
		image.Visible = uri ~= nil
		local fit = state:Get("settings.ui.effects.imageFit")
		if type(fit) ~= "string" or not FITS[fit] then fit = "Cover" end
		image.ScaleType = FITS[fit]
		if fit == "Tile" then image.TileSize = UDim2.fromOffset(256, 256) end
		local opacity = tonumber(state:Get("settings.ui.effects.imageOpacity"))
		if not opacity or opacity ~= opacity then opacity = 0.9 end
		image.ImageTransparency = 1 - math.clamp(opacity, 0, 1)
		overlay.BackgroundColor3 = theme.Background or theme.Surface
	end
	refreshImage()
	for _, path in ipairs({
		"settings.ui.effects.imageAsset",
		"settings.ui.effects.imageCustomPath",
		"settings.ui.effects.imageFit",
		"settings.ui.effects.imageOpacity",
	}) do
		local ok, disconnect = pcall(state.Subscribe, state, path, function()
			if canvas.Parent then refreshImage() end
		end)
		if ok and type(disconnect) == "function" then scope:OnCleanup(disconnect) end
	end

	local manager = EffectManager.Get(jk)
	local function apply(policy)
		local mode = Policy.BackgroundMode(policy, "Image", options.Preview == true)
		canvas.Visible = mode ~= "off"
		refreshImage()
	end
	local effect = {
		Name = "ImageBackground",
		Rate = 1,
		Paused = true,
		IsVisible = function() return canvas.Parent ~= nil and onScreen(canvas) end,
		Step = function() end,
		Refresh = apply,
	}
	manager:Register(effect, scope)
	apply(manager:Policy())
	scope:OnCleanup(function()
		pcall(function() canvas:Destroy() end)
	end)
	return { Canvas = canvas, Image = image, Refresh = refreshImage }
end

return ImageBackground
