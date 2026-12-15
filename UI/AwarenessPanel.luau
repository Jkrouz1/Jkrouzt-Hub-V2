-- UI/AwarenessPanel: the AWARENESS section of Settings: settings-save status (live), which notices the hub may show, the notice
-- log, and an honest table of what the hub can and cannot observe (verified / heuristic / unavailable).
-- Nothing here samples anything by itself: the optional scene-brightness hint is a separate opt-in handled by AwarenessWiring.
local ctx = ...
local Kit = ctx.Require("UI/PanelKit")
local Awareness = ctx.Require("Core/Awareness")
local Environment = ctx.Require("Core/Environment")
local Persistence = ctx.Require("Core/Persistence")
local AssetResolver = ctx.Require("UI/AssetResolver")
local EffectManager = ctx.Require("UI/EffectManager")

local Panel = {}

local function clock(seconds)
	return os.date("!%H:%M:%S", seconds) .. " UTC"
end

-- Plain-language description of the save status. Never claims more than is known.
function Panel.DescribeSave(status)
	if status.State == "unavailable" then
		return status.LoadDetail or "Settings are kept for this session only.", "warn"
	elseif status.State == "failed" then
		return "NOT SAVED: " .. tostring(status.LastError) .. ". Your latest changes exist only in memory. The hub keeps retrying, but they may be lost if the game closes.", "error"
	elseif status.State == "saving" then
		return "Saving...", "info"
	elseif status.State == "pending" or status.Dirty then
		return "Changes are waiting to be written (they are in memory only until then).", "info"
	end
	local when = status.LastSavedAt and ("Last saved " .. clock(status.LastSavedAt) .. (status.Verified == false and " (could not be read back to verify)" or " (verified)") .. ".") or "Nothing has needed saving yet."
	return "All changes are saved. " .. when, "ok"
end

function Panel.Render(parent, jk, theme, scope, order)
	local state = jk.State
	local kit = Kit.Create(parent, jk, theme, scope, order, "AwarenessSection")
	local render

	render = function()
		kit:Rebuild(function(b)
			b.heading("AwarenessHeading", "AWARENESS", "How the hub tells you about its own health, and what it can and cannot observe.")

			-- ---- settings saving (live)
			local status = Persistence.Status(jk)
			local text, level = Panel.DescribeSave(status)
			local loadNote = status.LoadDetail and (status.State == "unavailable" and "" or ("\n" .. status.LoadDetail)) or ""
			local height = Kit.WrapHeight(text .. loadNote, 50, 12)
			local card = b.card("AwarenessSaving", 34 + height + 8)
			b.text(card, "SETTINGS SAVING", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			local color = level == "error" and (theme.Danger or theme.Warning) or (level == "warn" and (theme.Warning or theme.Text) or theme.Text)
			local label = b.text(card, text .. loadNote, UDim2.new(1, -24, 0, height), UDim2.fromOffset(12, 24), color, 9, true)
			b.Scope:OnCleanup(state:Subscribe(Persistence.STATUS_PATH, function()
				if label.Parent then
					local current = Persistence.Status(jk)
					local next, nextLevel = Panel.DescribeSave(current)
					label.Text = next .. (current.LoadDetail and (current.State == "unavailable" and "" or ("\n" .. current.LoadDetail)) or "")
					label.TextColor3 = nextLevel == "error" and (theme.Danger or theme.Warning) or (nextLevel == "warn" and (theme.Warning or theme.Text) or theme.Text)
				end
			end))

			-- ---- notices
			local awareness = jk.Awareness
			local rows = #Awareness.Categories + 1
			local notices = b.card("AwarenessNotices", 10 + rows * 40 + 8)
			if awareness then
				b.toggleRow(notices, 10, "Show notices", "Master switch. Everything below is skipped when this is off (notices are still logged).", awareness:MasterEnabled(), function(value) awareness:SetEnabled("enabled", value); render() end, 14)
				for index, category in ipairs(Awareness.Categories) do
					b.toggleRow(notices, 10 + index * 40, category.Label, "", awareness:CategoryValue(category.Id), function(value) awareness:SetEnabled(category.Id, value); render() end, 1)
				end
			else
				b.text(notices, "Notices are not available yet.", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 12), theme.Muted, 9)
			end

			-- ---- recent notices
			local recent = awareness and awareness:Recent() or {}
			local shown = math.min(#recent, 6)
			local log = b.card("AwarenessLog", 34 + math.max(shown, 1) * 30 + 40)
			b.text(log, "RECENT NOTICES", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			if shown == 0 then
				b.text(log, "Nothing yet.", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 26), theme.Muted, 9)
			end
			for index = 1, shown do
				local entry = recent[index]
				local tag = entry.Shown and "" or ("  [" .. entry.Why:gsub("_", " ") .. "]")
				local line = b.text(log, clock(entry.Time) .. "  " .. entry.Title .. tag .. (entry.Suppressed > 0 and ("  x" .. (entry.Suppressed + 1)) or ""), UDim2.new(1, -24, 0, 26), UDim2.fromOffset(12, 26 + (index - 1) * 30), entry.Level == "Error" and (theme.Danger or theme.Warning) or theme.Muted, 9, true)
				line.TextTruncate = Enum.TextTruncate.AtEnd
			end
			b.button(log, "ClearNotices", "Clear list", UDim2.new(1, -24, 0, 26), UDim2.new(0, 12, 1, -34), function()
				if awareness then awareness:Clear() end
				render()
			end, theme.Text)

			-- ---- signals
			local assets = AssetResolver.Status()
			local systemReduced = EffectManager.SystemReduced()
			local environment = state:Get("runtime.environment")
			local values = {
				reducedMotion = systemReduced == nil and "unknown (the client does not expose it)" or (systemReduced and "on" or "off"),
				persistence = status.State .. (status.Dirty and ", changes pending" or ""),
				assetApi = (assets.ApiAvailable and "getcustomasset available" or "getcustomasset NOT available") .. ", " .. assets.Resolved .. " loaded, " .. assets.Missing .. " missing",
				themeContrast = "checked for custom themes when applied",
				effectGuard = "stops the constellation if a step is too slow",
				executorApis = (jk.Security and jk.Security:Status().Nested.Supported) and "setfenv available (nested review possible)" or "setfenv not available (nested review off)",
				sceneBrightness = (type(environment) == "table" and environment.Bucket) and (environment.Bucket .. " (estimate " .. string.format("%.2f", environment.Estimate or 0) .. ")") or "not sampling (hints are opt-in)",
			}
			local signalHeight = 0
			for _, signal in ipairs(Environment.Signals) do
				signalHeight = signalHeight + 14 + Kit.WrapHeight(signal.Detail .. (values[signal.Id] and ("  Now: " .. values[signal.Id]) or ""), 56, 12) + 8
			end
			local signalsCard = b.card("AwarenessSignals", 44 + signalHeight)
			b.text(signalsCard, "WHAT THE HUB CAN OBSERVE", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			b.text(signalsCard, "VERIFIED = read or computed directly.  HEURISTIC = a guess.  UNAVAILABLE = cannot be observed; no claim is made.", UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, 22), theme.Muted, 9, true)
			local y = 50
			local classColor = { verified = theme.Accent, heuristic = theme.Warning or theme.Text, unavailable = theme.Faint }
			for _, signal in ipairs(Environment.Signals) do
				local detail = signal.Detail .. (values[signal.Id] and ("  Now: " .. values[signal.Id]) or "")
				b.text(signalsCard, string.upper(signal.Class) .. "  " .. signal.Title, UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, y), classColor[signal.Class], 9)
				local detailHeight = Kit.WrapHeight(detail, 56, 12)
				b.text(signalsCard, detail, UDim2.new(1, -24, 0, detailHeight), UDim2.fromOffset(12, y + 14), theme.Muted, 9, true)
				y = y + 14 + detailHeight + 8
			end
		end)
	end

	render()
	return order + 1
end

return Panel
