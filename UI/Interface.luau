-- UI/Interface: style-agnostic UI runtime controller.
-- The selected renderer owns presentation; Registry/Lifecycle/State remain the source of truth.
local ctx = ...
local Notifications = ctx.Require("UI/Notifications")
local Lifecycle = ctx.Require("Core/Lifecycle")
local Components = ctx.Require("UI/Components")
local ThemeManager = ctx.Require("Core/ThemeManager")
local ThemeStore = ctx.Require("Core/ThemeStore")
local EffectManager = ctx.Require("UI/EffectManager")
local EffectPolicy = ctx.Require("Core/EffectPolicy")
local Icon = ctx.Require("UI/Icon")
local Environment = ctx.Require("Core/Environment")
local AwarenessWiring = ctx.Require("UI/AwarenessWiring") -- registers Components.CreateIcon (native control icons) before any widget is built
ThemeStore.UsePalettes(ThemeManager.Palette)

local Interface = {}

Interface.Definition = {
	Name = "Interface",
	Description = "Jkrouzt UI runtime",
	Category = "System",
	Type = "System",
	DefaultState = true,
	Hidden = true,
	RequiredCapabilities = { "Rendering" },

	Start = function(env)
		local jk, scope = env.Jkrouzt, env.Scope
		local configuredStyle = tostring((jk.Config.UI and jk.Config.UI.Style) or "Modern")
		local rendererScope, renderer, notifications, styleName, activeTheme
		local switching = false
		local logSubscription

		-- Style availability cannot change at runtime; resolve once so a missing style is not re-fetched on every Settings render.
		local styleCache
		local function availableStyles()
			if not styleCache then
				styleCache = {}
				for _, candidate in ipairs({ "Modern", "Mobile", "Classic", "Desktop" }) do
					local okStyle, style = ctx.TryRequire("UI/Styles/" .. candidate)
					if okStyle and type(style) == "table" and type(style.new) == "function" then
						styleCache[#styleCache + 1] = candidate
					end
				end
			end
			return { table.unpack(styleCache) } -- callers may sort their copy
		end

		-- persist == false is used for failure fallbacks so the user's saved style preference is never overwritten.
		local function buildStyle(requested, visible, persist)
			local okStyle, Style = ctx.TryRequire("UI/Styles/" .. requested)
			if not okStyle then
				return false, tostring(Style)
			end
			if type(Style) ~= "table" or type(Style.new) ~= "function" then
				return false, "style does not expose new(env)"
			end

			local selection = ThemeStore.Resolve(jk.State, jk.Log) -- never throws; a missing/invalid custom theme recovers to Default
			-- A global background choice (Settings > Effects) overrides the theme's style; per-style settings still come from the theme.
			local animation = selection.BackgroundAnimation
			local backgroundStyle, backgroundSource = EffectPolicy.ResolveBackgroundStyle(jk.State, animation and animation.Style)
			if backgroundSource == "setting" or not animation then
				animation = ThemeStore.NormalizeBackground(animation)
				animation.Style = backgroundStyle
			end
			ThemeManager.Apply(Style.Theme, selection.Name, selection.Colors, animation)
			Components.Depth = EffectManager.Get(jk):DepthStrength(selection) -- read by Components.Card while this renderer builds; 0 for built-in Default, effects off, or depth off
			-- Publish what was applied so Awareness can report recovered/repaired themes and low contrast (runtime only, never saved).
			do
				local colors = selection.Colors or ThemeManager.Palette(selection.Name)
				local issue = false
				if selection.Kind == "custom" then
					local issues = Environment.ContrastIssues(selection.Colors)
					if issues[1] then
						issue = string.format("%s is %.1f:1 (recommended %s or more)", issues[1].Label, issues[1].Ratio, tostring(issues[1].Required))
					end
				end
				jk.State:Set("runtime.theme", { Name = selection.Name, Kind = selection.Kind, Recovered = selection.Recovered == true, Reason = selection.Reason or false, Issue = issue, Light = Environment.IsLightTheme(colors) })
			end
			local newScope = Lifecycle.Scope.new("Interface/" .. requested, jk.Log)
			local rendererEnv = {}
			for key, value in pairs(env) do
				rendererEnv[key] = value
			end
			rendererEnv.Scope = newScope
			local okRenderer, newRenderer, reason = pcall(Style.new, rendererEnv)
			if not okRenderer or not newRenderer then
				newScope:Destroy()
				return false, tostring(okRenderer and reason or newRenderer)
			end

			local notificationOptions = {}
			for key, value in pairs(Style.Notifications or {}) do
				notificationOptions[key] = value
			end
			notificationOptions.Log = jk.Log:Tag("Notifications")
			notificationOptions.IsSuppressed = function(key)
				local suppressed = jk.State:Get("settings.notifications.suppressed")
				return type(suppressed) == "table" and suppressed[key] == true
			end
			notificationOptions.OnSuppress = function(key, title)
				local current = jk.State:Get("settings.notifications.suppressed")
				local nextMap = {}
				if type(current) == "table" then
					for existingKey, value in pairs(current) do
						if value == true then nextMap[existingKey] = true end
					end
				end
				nextMap[key] = true
				jk.State:Set("settings.notifications.suppressed", nextMap)
				jk.Log:Info("Notifications", "suppressed category '%s' (%s)", tostring(title), tostring(key))
				return true
			end
			local okNotifications, newNotifications = pcall(Notifications.new, newRenderer.NotificationGui or newRenderer.Gui, newScope, Style.Theme, notificationOptions)
			if not okNotifications or not newNotifications then
				newScope:Destroy()
				return false, tostring(okNotifications and newNotifications or newNotifications)
			end

			local previousScope = rendererScope
			if previousScope and jk.Sections and type(jk.Sections.ClearRendered) == "function" then jk.Sections:ClearRendered(previousScope) end
			activeTheme = Style.Theme or Components.DefaultTheme
			rendererScope = newScope
			renderer = newRenderer
			notifications = newNotifications
			styleName = requested
			if jk.UI then jk.UI.Style = requested end
			jk.Config.UI.Style = requested
			if persist ~= false then
				jk.State:Set("settings.ui.style", requested)
			end
			renderer:SetVisible(visible ~= false)
			if previousScope then
				previousScope:Destroy()
			end
			-- The previous renderer restores the theme it captured at construction. Reapply the
			-- new active style's theme after teardown so newly-created controls remain consistent.
			Components.Theme = activeTheme
			jk.State:Set("runtime.themeRevision", (tonumber(jk.State:Get("runtime.themeRevision")) or 0) + 1)
			if jk.PluginUI and type(jk.PluginUI.ThemeChanged) == "function" then
				pcall(function() jk.PluginUI:ThemeChanged() end)
			end
			return true
		end

		local initialStyle = configuredStyle
		local savedStyle = jk.State:Get("settings.ui.style")
		if type(savedStyle) == "string" and savedStyle ~= "" then
			initialStyle = savedStyle
		end
		local styles = availableStyles()
		local supportedInitial = false
		for _, candidate in ipairs(styles) do
			if candidate == initialStyle then
				supportedInitial = true
				break
			end
		end
		if not supportedInitial then
			initialStyle = "Modern"
		end

		local okBuild, buildReason = buildStyle(initialStyle, jk.Config.UI.StartVisible, true)
		if not okBuild then
			-- A broken style must not leave the hub without any UI: fall back, but keep the saved preference.
			jk.Log:Warn("Interface", "style '%s' failed to start (%s); trying a fallback", initialStyle, tostring(buildReason))
			local started = false
			for _, candidate in ipairs(styles) do
				if candidate ~= initialStyle then
					local okFallback, fallbackReason = buildStyle(candidate, jk.Config.UI.StartVisible, false)
					if okFallback then
						jk.Log:Warn("Interface", "running fallback style '%s'; saved style '%s' left unchanged", candidate, initialStyle)
						started = true
						break
					end
					jk.Log:Warn("Interface", "fallback style '%s' failed: %s", candidate, tostring(fallbackReason))
				end
			end
			if not started then
				error("UI style '" .. initialStyle .. "' failed to start: " .. tostring(buildReason), 0)
			end
		end

		local uis = jk.Services.UserInputService
		local keyboardConnection, keyReleaseConnection, focusReleaseConnection
		local keyIsDown = false
		local lastToggleAt = 0
		local TOGGLE_DEBOUNCE = 0.16
		local log = jk.Log:Tag("Interface")

		local function resolveToggleKey()
			local configured = tostring((jk.Config.UI and jk.Config.UI.ToggleKey) or "RightShift")
			local okKey, keyCode = pcall(function()
				return Enum.KeyCode[configured]
			end)
			if okKey then return keyCode end
			return nil
		end

		local function visibilityOf(target)
			if type(target.IsVisible) ~= "function" then return nil end
			local okVisible, value = pcall(function() return target:IsVisible() end)
			if okVisible then return value end
			return nil
		end

		-- Diagnostics for the toggle path are logged at Debug level (set Config.LogLevel = "Debug").
		-- Only toggle-key activity is logged; unrelated key events never reach the log history.
		local function toggleActiveRenderer(source)
			if switching then
				log:Debug("toggle ignored (%s): style switch in progress", tostring(source))
				return
			end
			local activeRenderer = renderer
			if not activeRenderer or type(activeRenderer.Toggle) ~= "function" then
				log:Warn("toggle ignored (%s): active renderer has no Toggle method", tostring(source))
				return
			end
			local now = os.clock()
			if now - lastToggleAt < TOGGLE_DEBOUNCE then
				log:Debug("toggle ignored (%s): debounce, %.3fs since last toggle", tostring(source), now - lastToggleAt)
				return
			end
			lastToggleAt = now
			local visibleBefore = visibilityOf(activeRenderer)
			local okToggle, reason = pcall(function()
				activeRenderer:Toggle()
			end)
			log:Debug("toggle (%s) style=%s visible %s -> %s ok=%s", tostring(source), tostring(styleName), tostring(visibleBefore), tostring(visibilityOf(activeRenderer)), tostring(okToggle))
			if not okToggle then
				jk.Log:Error("Interface", "renderer toggle failed (%s): %s", tostring(source), tostring(reason))
			end
		end

		local function bindKeyboard()
			if keyboardConnection then keyboardConnection:Disconnect(); keyboardConnection = nil end
			if keyReleaseConnection then keyReleaseConnection:Disconnect(); keyReleaseConnection = nil end
			if focusReleaseConnection then focusReleaseConnection:Disconnect(); focusReleaseConnection = nil end
			keyIsDown = false
			if not uis then
				log:Warn("keyboard toggle unavailable: UserInputService missing")
				return
			end
			local keyCode = resolveToggleKey()
			if not keyCode then
				log:Warn("configured toggle key is invalid: %s", tostring(jk.Config.UI.ToggleKey))
				return
			end

			-- The key is handled even when Roblox/executor UI marks the input as processed (see ClassicSpec).
			keyboardConnection = uis.InputBegan:Connect(function(input)
				if jk.KeybindCaptureActive then return end
				if input.KeyCode ~= keyCode then
					return
				end
				-- Advanced user bindings take precedence over the legacy global toggle key.
				-- This prevents one physical keypress from firing two unrelated actions.
				local assigned = jk.State:Get("settings.keybinds.bindings")
				if type(assigned) == "table" then
					for _, binding in pairs(assigned) do
						if type(binding) == "table" and binding.Key == keyCode.Name then return end
					end
				end
				if keyIsDown then
					log:Debug("toggle key press ignored: previous press has not been released")
					return
				end
				keyIsDown = true
				toggleActiveRenderer("InputBegan")
			end)
			keyReleaseConnection = uis.InputEnded:Connect(function(input)
				if input.KeyCode == keyCode then
					keyIsDown = false
				end
			end)
			focusReleaseConnection = uis.WindowFocusReleased:Connect(function()
				if keyIsDown then
					log:Debug("window focus lost while the toggle key was latched; releasing the latch")
				end
				keyIsDown = false
			end)
			scope:OnCleanup(function()
				if keyboardConnection then keyboardConnection:Disconnect(); keyboardConnection = nil end
				if keyReleaseConnection then keyReleaseConnection:Disconnect(); keyReleaseConnection = nil end
				if focusReleaseConnection then focusReleaseConnection:Disconnect(); focusReleaseConnection = nil end
			end)
		end
		bindKeyboard()

		local function rebindLog()
			if logSubscription then
				logSubscription()
				logSubscription = nil
			end
			logSubscription = jk.Log:Subscribe(function(entry)
				if entry.Level == "Error" and notifications then
					notifications:Push(entry.Tag, entry.Message, "Error", 6)
				end
			end)
			scope:OnCleanup(function()
				if logSubscription then
					logSubscription()
					logSubscription = nil
				end
			end)
		end
		rebindLog()

		-- Shared by SetStyle and Regenerate. The outgoing renderer plays its own close animation, then the
		-- incoming renderer is built and plays its own entrance. Requests are single-flight and latest-wins,
		-- so rapid repeated switches never overlap two interfaces or activate an obsolete renderer.
		local EXIT_SECONDS = { Modern = 0.36, Classic = 0.2, Mobile = 0.32, Desktop = 0.26 } -- time for each style's close motion to read as finished
		local destroyed = false
		local pendingRequest
		scope:OnCleanup(function()
			destroyed = true
			pendingRequest = nil
		end)

		local function performReplace(requested, label)
			local wasVisible = renderer and renderer:IsVisible() or false
			local oldStyle = styleName
			local oldRenderer = renderer
			if oldRenderer and wasVisible then
				pcall(function() oldRenderer:SetVisible(false, { Silent = true }) end)
				task.wait(EXIT_SECONDS[oldStyle] or 0.3)
				if destroyed then return end
			end
			local oldScope = rendererScope
			if oldScope then
				if jk.Sections and type(jk.Sections.ClearRendered) == "function" then jk.Sections:ClearRendered(oldScope) end
				rendererScope = nil
				renderer = nil
				notifications = nil
				oldScope:Destroy()
			end
			local ok, reason = buildStyle(requested, wasVisible, true)
			if ok then return end
			local rollbackOk, rollbackReason = buildStyle(oldStyle, wasVisible, true)
			if not rollbackOk then
				jk.Log:Error("Interface", "%s failed and rollback failed: %s", label, tostring(rollbackReason))
			elseif notifications then
				notifications:Push("Style switch failed", tostring(reason), "Error", 6)
			end
			jk.Log:Warn("Interface", "%s to '%s' failed: %s", label, tostring(requested), tostring(reason))
		end

		local function replaceRenderer(requested, label)
			if destroyed then
				return false, "interface is shutting down"
			end
			if switching then
				pendingRequest = { requested, label } -- latest request wins once the current transition ends
				return true
			end
			switching = true
			task.spawn(function()
				local current = { requested, label }
				while current and not destroyed do
					local okRun, runErr = pcall(performReplace, current[1], current[2])
					if not okRun then
						jk.Log:Error("Interface", "%s crashed: %s", tostring(current[2]), tostring(runErr))
					end
					current, pendingRequest = pendingRequest, nil
					if current and current[1] == styleName and current[2] == "style switch" then
						current = nil -- already showing the style that won the queue
					end
				end
				switching = false
			end)
			return true
		end

		local function switchStyle(requested)
			requested = tostring(requested or "")
			if requested == "" then
				return false, "style name required"
			end
			if requested == styleName and renderer and not switching then
				return true
			end
			local exists = false
			for _, candidate in ipairs(availableStyles()) do
				if candidate == requested then
					exists = true
					break
				end
			end
			if not exists then
				return false, "style '" .. requested .. "' is unavailable"
			end
			return replaceRenderer(requested, "style switch")
		end

		local function regenerate(requested)
			requested = requested ~= nil and tostring(requested) or styleName
			return replaceRenderer(requested, "UI regeneration")
		end

		jk.UI = {
			Style = styleName,
			GetStyle = function()
				return styleName
			end,
			GetTheme = function()
				return activeTheme or Components.Theme
			end,
			GetStyles = function()
				return availableStyles()
			end,
			SetStyle = function(_, requested)
				local ok, reason = switchStyle(requested)
				if ok then
					jk.UI.Style = styleName
				end
				return ok, reason
			end,
			Regenerate = function(_, requested)
				local ok, reason = regenerate(requested)
				if ok then
					jk.UI.Style = styleName
				end
				return ok, reason
			end,
			Show = function()
				if renderer then
					if type(renderer.SetMinimized) == "function" then pcall(function() renderer:SetMinimized(false) end) end
					renderer:SetVisible(true)
				end
			end,
			Open = function()
				if renderer then
					if type(renderer.SetMinimized) == "function" then pcall(function() renderer:SetMinimized(false) end) end
					renderer:SetVisible(true)
				end
			end,
			Hide = function()
				if renderer then renderer:SetVisible(false) end
			end,
			Minimize = function()
				if not renderer then return false, "renderer unavailable" end
				if type(renderer.SetMinimized) == "function" then
					local ok, reason = pcall(function() renderer:SetMinimized(true) end)
					return ok, ok and "minimized" or tostring(reason)
				end
				renderer:SetVisible(false) -- styles without a dedicated minimized state fall back to Hide
				return true, "hidden (this style has no separate minimize state)"
			end,
			Toggle = function()
				if renderer and not switching then renderer:Toggle() end
			end,
			IsVisible = function()
				return renderer and renderer:IsVisible() or false
			end,
			Notify = function(_, titleText, bodyText, level, duration, notificationOptions)
				if notifications then
					return notifications:Push(titleText, bodyText, level, duration, notificationOptions)
				end
				return nil
			end,
		}

		-- Section registration and lifecycle changes share the normal renderer rebuild path.
		-- Coalesce a burst (for example, a plugin registering several pages in Init) into one rebuild.
		if jk.Sections and type(jk.Sections.OnChange) == "function" then
			local rebuildQueued = false
			local unsubscribe = jk.Sections:OnChange(function()
				if rebuildQueued or destroyed then return end
				rebuildQueued = true
				task.defer(function()
					rebuildQueued = false
					if not destroyed and jk.UI then
						local ok, reason = jk.UI:Regenerate(jk.UI:GetStyle())
						if not ok then log:Warn("section navigation refresh failed: %s", tostring(reason)) end
					end
				end)
			end)
			scope:OnCleanup(unsubscribe)
		end

		-- Notices, the security prompt and the notice sources start once the first interface exists (notices need jk.UI:Notify).
		AwarenessWiring.Start(jk, function()
			return renderer and (renderer.NotificationGui or renderer.Gui) or nil
		end)

		scope:OnCleanup(function()
			if rendererScope then
				rendererScope:Destroy()
				rendererScope = nil
			end
			jk.UI = nil
		end)
	end,
}

return Interface
