-- UI/PanelKit: shared building blocks for Settings panels that rebuild part of their page (Security, Awareness).
-- Kit.Create gives a container with its OWN lifecycle scope: every Rebuild first cleans that scope and destroys the previous
-- children, so repeated rebuilds (add a rule, toggle a setting, change a mode) never accumulate connections or instances.
-- All colors come from the theme table passed in, so panels follow every built-in and custom theme. Heights are explicit
-- (the Settings page lays children out in a list), computed from the content that is actually placed.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Lifecycle = ctx.Require("Core/Lifecycle")

local Kit = {}
local GAP = 8

-- Approximate height for wrapped text: charsPerLine depends on the card width; callers pass a conservative value.
function Kit.WrapHeight(text, charsPerLine, lineHeight)
	local lines = 0
	for paragraph in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
		lines = lines + math.max(1, math.ceil(#paragraph / charsPerLine))
	end
	return lines * (lineHeight or 12)
end

function Kit.Create(parent, jk, theme, scope, order, name)
	local sub = Lifecycle.Scope.new(name, jk.Log)
	scope:OnCleanup(function()
		sub:Destroy()
	end)
	local container = Components.New("Frame", {
		Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, -4, 0, 10), LayoutOrder = order, Parent = parent,
	}, { Components.New("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }) })

	local kit = { Container = container, Scope = sub, Theme = theme, Jk = jk }

	-- fn(builder) is called after the previous content is cleaned up. The builder places blocks top to bottom.
	function kit:Rebuild(fn)
		sub:Cleanup()
		for _, child in ipairs(container:GetChildren()) do
			if not child:IsA("UIListLayout") then
				child:Destroy()
			end
		end
		local total, count = 0, 0
		local b = { Theme = theme, Scope = sub, Jk = jk, Kit = kit }

		function b.place(frame, height)
			count = count + 1
			frame.LayoutOrder = count
			frame.Size = UDim2.new(1, 0, 0, height)
			total = total + height + (count > 1 and GAP or 0)
			return frame
		end
		function b.heading(headingName, title, description)
			return b.place(Components.Section(container, { Name = headingName, Title = title, Description = description, Size = UDim2.new(1, 0, 0, 42) }), 42)
		end
		function b.card(cardName, height, background)
			local card = Components.Card(container, { Name = cardName, Size = UDim2.new(1, 0, 0, height), BackgroundColor3 = background or theme.Surface2 or theme.Surface, StrokeTransparency = 0.65, Radius = 7 })
			return b.place(card, height)
		end
		function b.text(into, value, size, position, color, textSize, wrap)
			return Components.Label({
				Parent = into, Text = value, Size = size, Position = position, TextColor3 = color or theme.Text, TextSize = textSize or 10,
				TextWrapped = wrap == true, TextYAlignment = wrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
			})
		end
		function b.button(into, buttonName, caption, size, position, callback, color)
			return Components.Button({
				Name = buttonName, Size = size, Position = position, Text = caption, TextSize = 9, TextColor3 = color or theme.Text,
				BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4, Parent = into,
			}, callback, sub)
		end
		-- Two-step button: first press arms it, the second within 4 s performs the action.
		function b.armed(into, buttonName, idle, armedCaption, size, position, action, idleColor)
			local armed = false
			local button
			button = b.button(into, buttonName, idle, size, position, function()
				if not armed then
					armed = true
					button.Text = armedCaption
					Components.SetButtonTextColor(button, theme.Danger or theme.Accent)
					sub:Delay(4, function()
						if armed then
							armed = false
							button.Text = idle
							Components.SetButtonTextColor(button, idleColor or theme.Text)
						end
					end)
				else
					armed = false
					action()
				end
			end, idleColor)
			return button
		end
		function b.textbox(into, boxName, value, placeholder, size, position)
			local box = Instance.new("TextBox")
			box.Name = boxName
			box.Size = size
			box.Position = position
			box.BackgroundColor3 = theme.Surface or theme.Background
			box.TextColor3 = theme.Text
			box.PlaceholderColor3 = theme.Muted
			box.PlaceholderText = placeholder
			box.Text = value or ""
			box.TextSize = 10
			box.Font = Components.Font.Regular
			box.ClearTextOnFocus = false
			box.TextXAlignment = Enum.TextXAlignment.Left
			box.Parent = into
			Components.Corner(5).Parent = box
			Components.Stroke(theme.Border, 0.55, 1).Parent = box
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 8)
			padding.Parent = box
			return box
		end
		-- A labelled row with a toggle on the right. Returns the toggle handle.
		function b.toggleRow(into, y, title, description, value, onChanged, descriptionHeight)
			b.text(into, title, UDim2.new(1, -90, 0, 16), UDim2.fromOffset(12, y), theme.Text, 10)
			b.text(into, description, UDim2.new(1, -90, 0, descriptionHeight or 26), UDim2.fromOffset(12, y + 17), theme.Muted, 9, true)
			local toggle = Components.Toggle(into, { Name = "Toggle_" .. title:gsub("%W", ""), Value = value == true, Width = 46, Height = 24, OnChanged = onChanged }, sub)
			toggle.Root.AnchorPoint = Vector2.new(1, 0)
			toggle.Root.Position = UDim2.new(1, -12, 0, y + 4)
			return toggle
		end
		-- A labelled row with a dropdown on the right. options = { { Label, Value } }.
		function b.dropdownRow(into, y, title, description, options, value, onChanged, width)
			b.text(into, title, UDim2.new(1, -(width or 140) - 30, 0, 16), UDim2.fromOffset(12, y), theme.Text, 10)
			b.text(into, description, UDim2.new(1, -(width or 140) - 30, 0, 26), UDim2.fromOffset(12, y + 17), theme.Muted, 9, true)
			local dropdown = Components.Dropdown(into, {
				Name = "Dropdown_" .. title:gsub("%W", ""), Options = options, Value = value, Width = width or 140, Height = 28, MaxPopupHeight = 150,
				UserInputService = jk.Services and jk.Services.UserInputService, OnChanged = onChanged,
			}, sub)
			dropdown.Root.AnchorPoint = Vector2.new(1, 0)
			dropdown.Root.Position = UDim2.new(1, -12, 0, y + 8)
			dropdown.Root.Size = UDim2.fromOffset(width or 140, 28)
			return dropdown
		end
		function b.finish()
			container.Size = UDim2.new(1, -4, 0, math.max(total, 1))
		end

		fn(b)
		b.finish()
	end

	return kit
end

return Kit
