-- UI/GameRiskPanel: explicit, user-initiated Game Risk Check and client protection diagnostics.
-- It is read-only and reports weak log heuristics separately from verified session facts.
local ctx = ...
local Kit = ctx.Require("UI/PanelKit")
local ClientProtection = ctx.Require("Core/ClientProtection")

local Panel = {}

function Panel.Render(parent, jk, theme, scope, order)
	local kit = Kit.Create(parent, jk, theme, scope, order, "GameRiskSection")
	local report = nil
	local render
	render = function()
		kit:Rebuild(function(b)
			b.heading("GameRiskHeading", "GAME RISK CHECK", "Run on demand before deciding whether to use Jkrouzt in the current experience. This is diagnostics, not an anti-cheat bypass or safety guarantee.")
			local card = b.card("GameRiskResult", report and 250 or 142)
			b.text(card, "CLIENT PROTECTION DIAGNOSTICS", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			if report then
				local color = report.Status == "caution" and (theme.Warning or theme.Danger) or (report.Status == "limited_visibility" and (theme.Warning or theme.Text) or theme.Text)
				b.text(card, report.Headline, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(12, 26), color, 10, true)
				local details = string.format("Universe %s · Place %s\nLogs scanned %d · Warnings %d · Errors %d\nHub features %d · Unavailable %d\nSource-review mode: %s",
					tostring(report.GameId or "?"), tostring(report.PlaceId or "?"), report.LogsScanned, report.Warnings, report.Errors,
					report.ModulesTotal, report.ModulesUnavailable, tostring(report.SecurityMode))
				b.text(card, details, UDim2.new(1, -24, 0, 72), UDim2.fromOffset(12, 64), theme.Muted, 9, true)
				local signals = {}
				for _, signal in ipairs(report.Signals) do signals[#signals + 1] = signal.Label .. " ×" .. tostring(signal.Count) end
				local signalText = #signals > 0 and table.concat(signals, "\n") or "No keyword signals in the scanned history."
				b.text(card, signalText, UDim2.new(1, -24, 0, 36), UDim2.fromOffset(12, 138), theme.Faint, 9, true)
				b.text(card, report.Decision, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(12, 176), theme.Muted, 8, true)
			else
				b.text(card, "Not run yet. Press Run Game Risk Check to read the current client log history and session facts. Nothing runs automatically.", UDim2.new(1, -24, 0, 54), UDim2.fromOffset(12, 30), theme.Muted, 9, true)
			end
			b.button(card, "RunGameRiskCheck", report and "RUN CHECK AGAIN" or "RUN GAME RISK CHECK", UDim2.new(1, -24, 0, 28), UDim2.new(0, 12, 1, -36), function()
				report = ClientProtection.Assess(jk)
				if jk.Log then jk.Log:Info("Game Risk Check completed: status=%s logs=%d signals=%d", tostring(report.Status), report.LogsScanned, report.SignalCount or 0) end
				if jk.UI and jk.UI.Notify then
					jk.UI:Notify("Game Risk Check", report.Headline .. " " .. report.Decision, report.Status == "caution" and "Warning" or "Info", 7)
				end
				render()
			end, theme.Accent)

			local limitsText = "This check cannot observe local Player:Kick calls, remote-triggered LocalScript execution paths, server-side anti-cheat, or server moderation decisions. Keyword matches can be false positives. A clean log is not proof of safety."
			local limitsHeight = Kit.WrapHeight(limitsText, 58, 12)
			local limits = b.card("GameRiskLimits", limitsHeight + 38)
			b.text(limits, "VISIBILITY LIMITS", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			b.text(limits, limitsText, UDim2.new(1, -24, 0, limitsHeight), UDim2.fromOffset(12, 26), theme.Muted, 9, true)
			local scopeText = "Jkrouzt's existing Security Gateway reviews source text that Jkrouzt itself fetches or compiles. It does not inspect every script inside the experience or prevent server enforcement. No log contents or identifiers are sent anywhere by this check."
			local scopeHeight = Kit.WrapHeight(scopeText, 58, 12)
			local scopeCard = b.card("GameRiskScope", scopeHeight + 38)
			b.text(scopeCard, "WHAT THE EXISTING SECURITY GATEWAY COVERS", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			b.text(scopeCard, scopeText, UDim2.new(1, -24, 0, scopeHeight), UDim2.fromOffset(12, 26), theme.Muted, 9, true)
		end)
	end
	render()
	return order + 1
end

return Panel
