-- UI/SecurityPrompt: the confirmation dialog the security gateway shows before running something that needs a decision.
--   * Shows what was requested (kind, address, host, size), the SHA-256 of the exact text reviewed, why it is being asked,
--     the indicators found (as heuristic signals), and a read-only preview of the source.
--   * Cancel is the primary action and the default for Escape, closing, errors and shutdown. There is NO timeout that approves.
--     "Continue once" runs this one source. "Trust this exact source" additionally remembers its hash (never its URL).
--   * Built on Core/Security/PromptCoordinator (serial, single-shot, always answers). Theme-aware: colors come from the active
--     theme; it lives in its own top-most ScreenGui so a renderer rebuild (theme change) cannot orphan a waiting script.
-- All source-derived text is shown with RichText off, so a source cannot inject formatting into the dialog.
local ctx = ...
local Components = ctx.Require("UI/Components")
local Lifecycle = ctx.Require("Core/Lifecycle")
local Coordinator = ctx.Require("Core/Security/PromptCoordinator")

local Prompt = {}

local KIND_LABEL = { url = "Remote source (address you entered)", scriptlist = "Script list entry", source = "Pasted or supplied source", plugin = "Plugin file", nested = "Code loaded by a running script" }
local STATUS_LABEL = {
	clean = "Reviewed: no medium or high indicators found (this is not proof of safety).",
	suspicious = "Reviewed: indicators found (heuristic signals, not proof of harm).",
	unavailable = "NOT reviewed: the source could not be inspected.",
	failed = "NOT reviewed: the inspection failed.",
	skipped = "Not inspected (protection is disabled).",
}

local function severityColor(theme, severity)
	if severity == "high" then
		return theme.Danger or theme.Warning or theme.Accent
	elseif severity == "medium" then
		return theme.Warning or theme.Accent
	end
	return theme.Muted
end

local function textBlock(parent, theme, text, color, size, order, font)
	return Components.New("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order,
		Text = text, TextColor3 = color, TextSize = size or 10, Font = font or Components.Font.Regular, TextWrapped = true, RichText = false,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = parent,
	})
end

-- hostGetter() -> a renderer ScreenGui (used only to find the container the overlay is placed in).
function Prompt.Create(jk, hostGetter)
	local function build(prompt, answer)
		local theme = Components.Theme
		local host = hostGetter and hostGetter() or nil
		local container = host and host:IsA("ScreenGui") and host.Parent or nil
		if not container then
			error("no interface is available to show the security prompt")
		end
		local scope = Lifecycle.Scope.new("SecurityPrompt", jk.Log)
		local gui = Instance.new("ScreenGui")
		gui.Name = "JkrouztSecurityPrompt"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.DisplayOrder = 30000
		gui.Parent = container
		scope:Connect(gui.Destroying, function() answer(nil) end) -- never leave a script waiting if the dialog is destroyed

		local overlay = Components.New("Frame", { Name = "Dim", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, BorderSizePixel = 0, Active = true, Parent = gui })
		local card = Components.Card(overlay, { Name = "Dialog", Size = UDim2.fromScale(0.94, 0.86), BackgroundColor3 = theme.Surface2 or theme.Surface, StrokeColor = (prompt.Level == "high" and (theme.Danger or theme.Accent)) or theme.Border, StrokeTransparency = 0.3, Radius = 10 })
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Position = UDim2.fromScale(0.5, 0.5)
		Components.New("UISizeConstraint", { MaxSize = Vector2.new(460, 600), Parent = card })

		Components.Label({ Parent = card, Text = "REVIEW BEFORE RUNNING", Size = UDim2.new(1, -24, 0, 20), Position = UDim2.fromOffset(12, 10), TextColor3 = theme.Text, TextSize = 13 })
		Components.Label({ Parent = card, Text = "Mode: " .. tostring(prompt.Mode) .. ".  Cancel stops it; nothing runs unless you choose Continue.", Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 32), TextColor3 = theme.Muted, TextSize = 9 })

		local scroller = Components.New("ScrollingFrame", {
			Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 52), Size = UDim2.new(1, -24, 1, -118),
			CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4, ScrollBarImageColor3 = theme.Border, Parent = card,
		}, { Components.New("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })

		local order = 0
		local function add(text, color, size, font)
			order = order + 1
			return textBlock(scroller, theme, text, color, size, order, font)
		end
		add(KIND_LABEL[prompt.Kind] or "Source", theme.Accent, 10, Components.Font.Bold)
		if prompt.Name and prompt.Name ~= "" then add("Label (supplied by the requester, NOT verified): " .. prompt.Name, theme.Muted, 9) end
		if prompt.Url then add("Address: " .. prompt.Url, theme.Text, 9) end
		if prompt.Host then add("Host: " .. prompt.Host .. (prompt.TrustedHost and "  (on your trusted list; trust does not remove findings)" or ""), theme.Text, 9) end
		add("Size: " .. tostring(prompt.Size) .. " bytes", theme.Muted, 9)
		add("SHA-256 of the exact text reviewed:\n" .. tostring(prompt.Hash), theme.Muted, 9, Components.Font.Code or Components.Font.Regular)
		add(STATUS_LABEL[prompt.Status] or tostring(prompt.Status), (prompt.Status == "clean") and theme.Muted or (theme.Warning or theme.Accent), 10, Components.Font.Bold)
		for _, reason in ipairs(prompt.Reasons or {}) do
			add("- " .. reason, theme.Text, 9)
		end
		if #(prompt.Findings or {}) > 0 then
			add("INDICATORS", theme.Faint, 9, Components.Font.Bold)
			for _, finding in ipairs(prompt.Findings) do
				add(string.upper(finding.Severity) .. "  " .. finding.Title .. (finding.Line and ("  (line " .. finding.Line .. ")") or "") .. "\n" .. tostring(finding.Detail) .. (finding.Sample and ("\n> " .. finding.Sample) or ""), severityColor(theme, finding.Severity), 9)
			end
		end
		add("SOURCE PREVIEW (read-only" .. (prompt.PreviewTruncated and ", first part only" or "") .. ")", theme.Faint, 9, Components.Font.Bold)
		local preview = add(tostring(prompt.Preview), theme.Muted, 9, Components.Font.Code or Components.Font.Regular)
		preview.BackgroundTransparency = 0
		preview.BackgroundColor3 = theme.Surface or theme.Background
		add("Heuristic review can miss things and can be wrong. It is not a sandbox: once you continue, the code runs with the executor's full access.", theme.Faint, 9)

		-- footer: Cancel is first and primary
		local buttons = { { "Cancel", nil, theme.Accent } }
		buttons[#buttons + 1] = { "Continue once", "continue", theme.Text }
		if prompt.CanTrust then buttons[#buttons + 1] = { "Trust exact source", "trust", theme.Text } end
		for index, button in ipairs(buttons) do
			local width = 1 / #buttons
			local control = Components.Button({
				Name = "Choice_" .. index, Text = button[1], TextSize = 10, TextColor3 = button[3], BackgroundColor3 = theme.Surface3, HoverColor = theme.Surface4,
				Size = UDim2.new(width, -6, 0, 34), Position = UDim2.new(width * (index - 1), 3, 1, -46), Parent = card,
			}, function() answer(button[2]) end, scope)
			if index == 1 then control.Name = "CancelButton" end
		end
		local input = jk.Services and jk.Services.UserInputService
		if input then
			scope:Connect(input.InputBegan, function(event)
				if event.KeyCode == Enum.KeyCode.Escape then answer(nil) end
			end)
		end
		return function()
			scope:Destroy()
			pcall(function() gui:Destroy() end)
		end
	end

	local coordinator = Coordinator.new({
		NewWaiter = function()
			local event = Instance.new("BindableEvent")
			local done, value = false, nil
			local waiter = {}
			function waiter.Wait()
				if not done then
					event.Event:Wait()
				end
				return value
			end
			function waiter.Resolve(result)
				if not done then
					done, value = true, result
					event:Fire() -- not destroyed here: destroying right after Fire can cancel the waiting thread's wake-up; the event is unparented and is collected normally
				end
			end
			return waiter
		end,
		Show = build,
	})
	return {
		Ask = function(_, prompt) return coordinator:Ask(prompt) end,
		Shutdown = function() coordinator:Shutdown() end,
	}
end

return Prompt
