-- Core/IntroSkip: explicit "Skip Intro" button, attached to the intro overlay from outside.
-- Core/IntroPlayer.luau stays untouched: this module only parents one button to the controller's
-- ScreenGui and calls the controller's public Skip(). The gui is destroyed by the player itself, which
-- takes the button with it, so there is nothing to clean up and no extra connection outlives the intro.
local IntroSkip = {}

function IntroSkip.Attach(controller)
	if type(controller) ~= "table" or typeof(controller.Gui) ~= "Instance" or type(controller.Skip) ~= "function" then
		return nil
	end
	local gui = controller.Gui
	if not gui.Parent or gui:FindFirstChild("SkipIntro") then
		return nil -- already attached (or the intro is already gone)
	end
	local TweenService = game:GetService("TweenService")

	-- A wrapper frame keeps the button clear of rounded screen corners / home indicators.
	local holder = Instance.new("Frame")
	holder.Name = "SkipIntro"
	holder.AnchorPoint = Vector2.new(1, 1)
	holder.Position = UDim2.new(1, -20, 1, -24)
	holder.Size = UDim2.fromOffset(148, 46)
	holder.BackgroundTransparency = 1
	holder.ZIndex = 50
	holder.Parent = gui

	local button = Instance.new("TextButton")
	button.Name = "SkipIntroButton"
	button.Size = UDim2.fromScale(1, 1)
	button.BackgroundColor3 = Color3.fromRGB(18, 23, 34)
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Active = true
	button.Text = ""
	button.TextColor3 = Color3.fromRGB(244, 247, 255)
	button.TextTransparency = 1
	button.TextSize = 14
	button.Font = Enum.Font.GothamMedium
	button.ZIndex = 51
	button.Parent = holder

	-- Use the packaged semantic skip icon instead of a text-glyph arrow. Keep the label
	-- in its own region so icon and text never compete for the same pixels.
	local skipIcon = Instance.new("ImageLabel")
	skipIcon.Name = "SkipIntroIcon"
	skipIcon.BackgroundTransparency = 1
	skipIcon.BorderSizePixel = 0
	skipIcon.Size = UDim2.fromOffset(18, 18)
	skipIcon.Position = UDim2.new(0, 13, 0.5, -9)
	skipIcon.Image = ""
	skipIcon.ScaleType = Enum.ScaleType.Fit
	skipIcon.ZIndex = 52
	skipIcon.Parent = button
	local resolved = false
	for _, path in ipairs({"Jkrouzt/Assets/Icons/PNG/skip-forward.png", "Assets/Icons/PNG/skip-forward.png", "Icons/PNG/skip-forward.png"}) do
		local ok, uri = pcall(function()
			local fn = getcustomasset or getsynasset
			if type(fn) == "function" then return fn(path) end
		end)
		if ok and type(uri) == "string" and uri ~= "" then skipIcon.Image = uri; resolved = true; break end
	end
	if not resolved then skipIcon.Visible = false end
	local skipLabel = Instance.new("TextLabel")
	skipLabel.Name = "SkipIntroLabel"
	skipLabel.BackgroundTransparency = 1
	skipLabel.BorderSizePixel = 0
	skipLabel.Position = UDim2.new(0, resolved and 38 or 0, 0, 0)
	skipLabel.Size = UDim2.new(1, resolved and -42 or 0, 1, 0)
	skipLabel.Font = Enum.Font.GothamMedium
	skipLabel.Text = "Skip Intro"
	skipLabel.TextColor3 = button.TextColor3
	skipLabel.TextSize = 14
	skipLabel.TextXAlignment = resolved and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
	skipLabel.ZIndex = 52
	skipLabel.Parent = button
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(116, 159, 255)
	stroke.Transparency = 1
	stroke.Thickness = 1
	stroke.Parent = button

	local info = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(button, info, { BackgroundTransparency = 0.25, TextTransparency = 0 }):Play()
	TweenService:Create(stroke, info, { Transparency = 0.45 }):Play()

	local used = false
	button.Activated:Connect(function()
		if used then
			return
		end
		used = true
		skipLabel.Text = "Skipping…"
		button.Active = false
		pcall(controller.Skip)
	end)
	return button
end

return IntroSkip
