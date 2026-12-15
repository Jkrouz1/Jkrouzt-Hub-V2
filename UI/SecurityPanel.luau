-- UI/SecurityPanel: the SECURITY section of Settings. Rendered by the shared SettingsPanel, so Modern, Classic and Mobile all get
-- it; colors come from the active theme. Every control calls Core/Security/Config (validation lives there) and then rebuilds this
-- panel's region through its own lifecycle scope, so repeated changes never accumulate connections or instances.
-- Wording rule: nothing here calls a mode "safe". Disabled says what it stops doing; heuristics are called signals, not proof.
local ctx = ...
local Kit = ctx.Require("UI/PanelKit")
local Config = ctx.Require("Core/Security/Config")
local History = ctx.Require("Core/Security/History")
local Telemetry = ctx.Require("Core/Security/Telemetry")
local Gateway = ctx.Require("Core/Security/Gateway")

local Panel = {}

local LISTS = {
	{ Id = "blockedHosts", Title = "BLOCKED HOSTS", Kind = "host", Placeholder = "example.com or *.example.com",
		Help = "Never fetched or run, in every mode including Disabled. Block rules always win over trust." },
	{ Id = "blockedHashes", Title = "BLOCKED SOURCES (SHA-256)", Kind = "hash", Placeholder = "64-character SHA-256 hash",
		Help = "This exact content is never run, whatever address it comes from, in every mode." },
	{ Id = "trustedHosts", Title = "TRUSTED HOSTS", Kind = "host", Placeholder = "example.com or *.example.com",
		Help = "Full Protection skips its 'unknown host' question for these. Findings are still shown and block rules still win." },
	{ Id = "trustedHashes", Title = "TRUSTED SOURCES (SHA-256)", Kind = "hash", Placeholder = "64-character SHA-256 hash",
		Help = "These exact bytes run without a question (also added by 'Trust this exact source'). Edited content is reviewed again." },
}
local PRECEDENCE = "Order applied to every request:\n1. Address rules: https only, no credentials in the URL (always)\n2. Block rules: blocked source, then blocked host (always, even Disabled)\n3. Disabled mode: allow without inspection\n4. Trusted exact source, or approved earlier in this run\n5. Inspection result: failed or unreviewable sources are blocked (Full) or asked about (Warn Only)\n6. Suspicious findings: ask (or block high risk if enabled in Full)\n7. Clean: ask only for odd addresses and, in Full, unknown hosts\nA trusted host never hides findings and never overrides a block rule."

local MAX_OPTIONS = { { Label = "25 entries", Value = 25 }, { Label = "50 entries", Value = 50 }, { Label = "100 entries", Value = 100 }, { Label = "250 entries", Value = 250 }, { Label = "500 entries", Value = 500 }, { Label = "Off (record nothing)", Value = 0 } }
local DAYS_OPTIONS = { { Label = "7 days", Value = 7 }, { Label = "30 days", Value = 30 }, { Label = "90 days", Value = 90 }, { Label = "1 year", Value = 365 }, { Label = "Until size limit", Value = 0 } }

local function clock(seconds)
	return os.date("!%m-%d %H:%M", seconds) .. " UTC"
end

function Panel.Render(parent, jk, theme, scope, order)
	local state = jk.State
	local gateway = jk.Security
	local kit = Kit.Create(parent, jk, theme, scope, order, "SecuritySection")
	local drafts, messages = {}, {}
	local pendingDisable = false
	local render

	local function notifySecurity(title, body, level)
		if jk.Awareness then
			jk.Awareness:Post("security", "setting:" .. title, title, body, level or "Info", { Urgent = true, Cooldown = 5 })
		end
	end

	render = function()
		kit:Rebuild(function(b)
			b.heading("SecurityHeading", "SECURITY", "Reviews source text before it runs. Review is heuristic: a signal, not proof, and not a sandbox.")
			if not gateway then
				local card = b.card("SecurityUnavailable", 56)
				b.text(card, "The security gateway is not available, so nothing that compiles source text will run (plugins are not loaded).", UDim2.new(1, -24, 0, 36), UDim2.fromOffset(12, 10), theme.Danger or theme.Warning, 10, true)
				return
			end
			local cfg = gateway:Config()
			local info = gateway:Status()

			-- ---- status
			local lines = {}
			lines[#lines + 1] = "Nested loadstring review: " .. (not info.Nested.Enabled and "off" or (info.Nested.Supported and "on (best effort; code can still reach the executor's own loadstring)" or "enabled, but this executor does not support it"))
			lines[#lines + 1] = "Telemetry: " .. (info.Telemetry.Enabled and ("on, sends to " .. tostring(info.Telemetry.Destination)) or "off")
			lines[#lines + 1] = string.format("Rules: %d blocked hosts, %d blocked sources, %d trusted hosts, %d trusted sources", info.Rules.BlockedHosts, info.Rules.BlockedHashes, info.Rules.TrustedHosts, info.Rules.TrustedHashes)
			for _, problem in ipairs(info.Problems) do
				lines[#lines + 1] = "Repaired: " .. problem
			end
			local detailHeight = Kit.WrapHeight(info.Detail, 52, 12)
			local linesHeight = Kit.WrapHeight(table.concat(lines, "\n"), 56, 12)
			local status = b.card("SecurityStatus", 40 + detailHeight + linesHeight + 8)
			b.text(status, string.upper(info.Label), UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 8), info.Reduced and (theme.Warning or theme.Danger) or theme.Accent, 11)
			b.text(status, info.Detail, UDim2.new(1, -24, 0, detailHeight), UDim2.fromOffset(12, 28), info.Reduced and (theme.Warning or theme.Text) or theme.Muted, 9, true)
			b.text(status, table.concat(lines, "\n"), UDim2.new(1, -24, 0, linesHeight), UDim2.fromOffset(12, 34 + detailHeight), theme.Faint, 9, true)

			-- ---- mode
			local mode = b.card("SecurityMode", pendingDisable and 168 or 84)
			b.text(mode, "PROTECTION MODE", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			local choices = { { "full", "Full Protection" }, { "warn", "Warn Only" }, { "off", "Disabled" } }
			for index, choice in ipairs(choices) do
				local current = cfg.Mode == choice[1]
				b.button(mode, "Mode_" .. choice[1], (current and "• " or "") .. choice[2], UDim2.new(1 / 3, -6, 0, 30), UDim2.new((index - 1) / 3, 3, 0, 28), function()
					if choice[1] == cfg.Mode then
						return
					end
					if choice[1] == "off" then
						pendingDisable = true
						render()
						return
					end
					pendingDisable = false
					Config.SetMode(state, choice[1])
					History.Record(state, gateway:Config(), { Kind = "settings", Outcome = "mode_changed", Code = "to_" .. choice[1] }, os.time())
					notifySecurity("Security mode changed", "Now: " .. Gateway.Describe(choice[1]).Label .. ".", choice[1] == "full" and "Success" or "Warning")
					render()
				end, current and (choice[1] == "off" and (theme.Warning or theme.Accent) or theme.Accent) or theme.Text)
			end
			b.text(mode, "Full: review, ask or block. Warn Only: review and ask. Disabled: no review and no questions (block rules still apply).", UDim2.new(1, -24, 0, 26), UDim2.fromOffset(12, 62), theme.Muted, 9, true)
			if pendingDisable then
				b.text(mode, "Turn off inspection and prompts?", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 92), theme.Warning or theme.Danger, 10)
				b.text(mode, "Sources will run without being inspected and without asking you. This reduces protection; it does not make anything safe. Block rules and https-only rules still apply, and the status will show reduced protection.", UDim2.new(1, -24, 0, 36), UDim2.fromOffset(12, 110), theme.Muted, 9, true)
				b.button(mode, "ConfirmDisable", "Disable", UDim2.new(0.5, -6, 0, 26), UDim2.new(0, 3, 1, -32), function()
					pendingDisable = false
					Config.SetMode(state, "off")
					History.Record(state, gateway:Config(), { Kind = "settings", Outcome = "mode_changed", Code = "to_off" }, os.time())
					notifySecurity("Security reduced", "Inspection and prompts are off. Block rules still apply.", "Warning")
					render()
				end, theme.Warning or theme.Danger)
				b.button(mode, "KeepProtection", "Keep protection", UDim2.new(0.5, -6, 0, 26), UDim2.new(0.5, 3, 1, -32), function()
					pendingDisable = false
					render()
				end, theme.Accent)
			end

			-- ---- options
			local options = b.card("SecurityOptions", 10 + 3 * 50 + 4)
			b.toggleRow(options, 10, "Block high-risk sources (Full only)", "Stop, instead of asking, when a source has high-severity indicators.", cfg.BlockHighRisk, function(value) Config.SetFlag(state, "blockHighRisk", value); render() end)
			b.toggleRow(options, 60, "Review nested loads", "Also review code that reviewed scripts load themselves, where the executor allows it. Best effort, bypassable.", cfg.Nested, function(value) Config.SetFlag(state, "nested", value); render() end, 38)
			b.toggleRow(options, 120, "Remind me at startup", "Show a notice when protection is Warn Only or Disabled.", cfg.ReducedNotice, function(value) Config.SetFlag(state, "reducedNotice", value); render() end)

			-- ---- rules
			local precedenceHeight = Kit.WrapHeight(PRECEDENCE, 54, 12)
			local precedence = b.card("SecurityPrecedence", precedenceHeight + 34)
			b.text(precedence, "HOW RULES ARE APPLIED", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 8), theme.Faint, 9)
			b.text(precedence, PRECEDENCE, UDim2.new(1, -24, 0, precedenceHeight), UDim2.fromOffset(12, 26), theme.Muted, 9, true)
			local listRules = { blockedHosts = cfg.BlockedHosts, blockedHashes = cfg.BlockedHashes, trustedHosts = cfg.TrustedHosts, trustedHashes = cfg.TrustedHashes }
			for _, list in ipairs(LISTS) do
				local rules = listRules[list.Id]
				local helpHeight = Kit.WrapHeight(list.Help, 54, 12)
				local card = b.card("Rules_" .. list.Id, 30 + helpHeight + 38 + 18 + #rules * 28 + 6)
				b.text(card, list.Title .. " (" .. #rules .. ")", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 8), theme.Text, 10)
				b.text(card, list.Help, UDim2.new(1, -24, 0, helpHeight), UDim2.fromOffset(12, 26), theme.Muted, 9, true)
				local top = 30 + helpHeight
				local box = b.textbox(card, "Add_" .. list.Id, drafts[list.Id] or "", list.Placeholder, UDim2.new(1, -96, 0, 28), UDim2.fromOffset(12, top))
				b.Scope:Connect(box:GetPropertyChangedSignal("Text"), function() drafts[list.Id] = box.Text end)
				b.button(card, "AddButton_" .. list.Id, "Add", UDim2.fromOffset(72, 28), UDim2.new(1, -84, 0, top), function()
					local ok, result, extra = Config.AddRule(state, list.Id, box.Text, list.Kind == "hash" and "added in Settings" or nil)
					if ok then
						drafts[list.Id] = nil
						messages[list.Id] = extra and { extra, false } or nil
					else
						messages[list.Id] = { tostring(result), true }
					end
					render()
				end, theme.Accent)
				local message = messages[list.Id]
				b.text(card, message and message[1] or "", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, top + 32), message and message[2] and (theme.Danger or theme.Warning) or theme.Muted, 9)
				for index, rule in ipairs(rules) do
					local y = top + 50 + (index - 1) * 28
					local label = list.Kind == "host" and ((rule.Sub and "*." or "") .. rule.Host) or (rule.Hash:sub(1, 16) .. "..." .. ((rule.Note and rule.Note ~= "") and ("  " .. rule.Note) or ""))
					local text = b.text(card, label, UDim2.new(1, -110, 0, 22), UDim2.fromOffset(12, y), theme.Text, 9)
					text.TextTruncate = Enum.TextTruncate.AtEnd
					b.button(card, "Remove_" .. rule.Id, "Remove", UDim2.fromOffset(72, 22), UDim2.new(1, -84, 0, y), function()
						Config.RemoveRule(state, list.Id, rule.Id)
						render()
					end, theme.Muted)
				end
			end

			-- ---- exact-version plugin permissions (explicit allow/deny; stale hashes never match edited files)
			local permissionRows, permissionByName = {}, {}
			for _, saved in ipairs(Config.PluginPermissions(state)) do
				local key = saved.Name:lower()
				permissionByName[key] = { Name = saved.Name, Hash = saved.Hash, Decision = saved.Decision, Loaded = false }
			end
			for _, plugin in ipairs(jk.Plugins and jk.Plugins:List() or {}) do
				if type(plugin.SourceHash) == "string" and #plugin.SourceHash == 64 then
					local key = plugin.Name:lower()
					local existing = permissionByName[key]
					permissionByName[key] = { Name = plugin.Name, Hash = plugin.SourceHash, Decision = existing and existing.Hash == plugin.SourceHash and existing.Decision or nil, Loaded = true, Stale = existing ~= nil and existing.Hash ~= plugin.SourceHash }
				end
			end
		for _, record in pairs(permissionByName) do permissionRows[#permissionRows + 1] = record end
			table.sort(permissionRows, function(a, b) return a.Name:lower() < b.Name:lower() end)
			local permissions = b.card("PluginPermissions", 64 + math.max(#permissionRows, 1) * 112)
			b.text(permissions, "PLUGIN SOURCE PERMISSIONS", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 8), theme.Text, 10)
			b.text(permissions, "Choose future load behavior for an exact plugin name and SHA-256. Edited files return to normal review. Allow never overrides mandatory security blocks; Deny unloads the active plugin.", UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, 26), theme.Muted, 8, true)
			if #permissionRows == 0 then
				b.text(permissions, "Load a plugin to set an exact-version preference.", UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, 62), theme.Faint, 9)
			else
				for index, record in ipairs(permissionRows) do
					local y = 62 + (index - 1) * 112
					local stateText = record.Loaded and "loaded" or "not loaded"
					if record.Stale then stateText = stateText .. " · saved choice is for a different hash" end
					if record.Decision then stateText = stateText .. " · " .. string.upper(record.Decision) end
					b.text(permissions, record.Name .. " · " .. stateText .. "\nSHA-256 " .. record.Hash:sub(1, 16) .. "…", UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, y), theme.Text, 9, true)
					if record.Loaded then
						b.button(permissions, "AllowPlugin_" .. record.Name, "Allow future loads of this version", UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, y + 34), function()
							local ok, why = Config.SetPluginPermission(state, record.Name, record.Hash, "allow")
							if not ok then notifySecurity("Plugin permission", tostring(why), "Warning") else notifySecurity("Plugin version allowed", "Allowed " .. record.Name .. " only while its source hash remains unchanged.", "Warning") end
							render()
						end, theme.Accent)
						b.button(permissions, "DenyPlugin_" .. record.Name, "Deny this exact version", UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, y + 60), function()
							local ok, why = Config.SetPluginPermission(state, record.Name, record.Hash, "deny")
							if not ok then
								notifySecurity("Plugin permission", tostring(why), "Warning")
							else
								local unloaded, unloadReason = jk.Plugins:Unload(record.Name)
								notifySecurity("Plugin version denied", "Denied " .. record.Name .. " at this source hash." .. (unloaded and " The active plugin was unloaded." or (" The active plugin could not be unloaded: " .. tostring(unloadReason))), "Warning")
							end
							render()
						end, theme.Warning or theme.Danger)
					end
					if permissionByName[record.Name:lower()] then
						b.button(permissions, "RevokePlugin_" .. record.Name, "Revoke saved choice", UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, y + 86), function()
							Config.RemovePluginPermission(state, record.Name)
							notifySecurity("Plugin permission revoked", "" .. record.Name .. " will use normal review again.", "Info")
							render()
						end, theme.Muted)
					end
				end
			end

			-- ---- history
			local entries = History.List(state, 8)
			local historyCard = b.card("SecurityHistory", 226 + 16 + math.max(#entries, 1) * 36 + 44)
			b.toggleRow(historyCard, 10, "Record security history", "Keeps outcome, time, source fingerprint and host. Never the source text or full URLs.", cfg.History.Enabled, function(value) Config.SetHistory(state, "enabled", value); render() end, 38)
			b.toggleRow(historyCard, 70, "Include the host name", "Without it only the fingerprint is kept.", cfg.History.StoreHost, function(value) Config.SetHistory(state, "storeHost", value); render() end)
			b.dropdownRow(historyCard, 120, "Keep at most", "Older entries are removed first.", MAX_OPTIONS, cfg.History.Max, function(value) Config.SetHistory(state, "max", value); render() end)
			b.dropdownRow(historyCard, 170, "Keep for", "Entries older than this are removed.", DAYS_OPTIONS, cfg.History.Days, function(value) Config.SetHistory(state, "days", value); render() end)
			local listTop = 226
			b.text(historyCard, "RECENT DECISIONS", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, listTop - 4), theme.Faint, 9)
			if #entries == 0 then
				b.text(historyCard, "Nothing recorded.", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, listTop + 12), theme.Muted, 9)
			end
			for index, entry in ipairs(entries) do
				local y = listTop + 12 + (index - 1) * 36
				local description = string.format("%s  %s  %s%s%s", clock(entry.Time), tostring(entry.Outcome), tostring(entry.Kind), entry.Actor and (" · " .. entry.Actor) or "", entry.Host and (" · " .. entry.Host) or "")
				local line = b.text(historyCard, description, UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, y), theme.Text, 9)
				line.TextTruncate = Enum.TextTruncate.AtEnd
				local detail = string.format("%s · %s%s%s", tostring(entry.Action or "decision"), tostring(entry.Code or "unknown"), entry.Rule and (" · rule " .. entry.Rule) or "", entry.Hash and (" · SHA-256 " .. entry.Hash:sub(1, 12)) or "")
				local detailLine = b.text(historyCard, detail .. (entry.Reason and (" · " .. entry.Reason) or ""), UDim2.new(1, -24, 0, 18), UDim2.fromOffset(12, y + 15), theme.Muted, 8, true)
				detailLine.TextTruncate = Enum.TextTruncate.AtEnd
			end
			b.armed(historyCard, "ClearHistory", "Clear history", "Clear all entries?", UDim2.new(1, -24, 0, 26), UDim2.new(0, 12, 1, -34), function()
				local removed = History.Clear(state)
				messages.history = { "Cleared " .. removed .. " entr" .. (removed == 1 and "y" or "ies") .. ".", false }
				render()
			end, theme.Text)

			-- ---- telemetry
			local preview = Telemetry.Preview(cfg, jk.Version)
			local previewText = "Sent when enabled:\n- " .. table.concat(preview.Included, "\n- ") .. "\nNever sent:\n- " .. table.concat(preview.Excluded, "\n- ") .. "\nExample: " .. preview.Sample
			local previewHeight = Kit.WrapHeight(previewText, 54, 12)
			local telemetryCard = b.card("SecurityTelemetry", 24 + 36 + 18 + 2 * 50 + previewHeight + 20)
			b.text(telemetryCard, "OPTIONAL WEBHOOK REPORTS (OFF BY DEFAULT)", UDim2.new(1, -24, 0, 16), UDim2.fromOffset(12, 8), theme.Text, 10)
			local urlBox = b.textbox(telemetryCard, "TelemetryUrl", drafts.telemetryUrl or (cfg.Telemetry.UrlValid and "Saved. Paste a new URL to replace it." or ""), "https://discord.com/api/webhooks/...", UDim2.new(1, -96, 0, 28), UDim2.fromOffset(12, 28))
			b.Scope:Connect(urlBox:GetPropertyChangedSignal("Text"), function() drafts.telemetryUrl = urlBox.Text end)
			b.button(telemetryCard, "SaveTelemetryUrl", "Save", UDim2.fromOffset(72, 28), UDim2.new(1, -84, 0, 28), function()
				local ok, why = Config.SetTelemetry(state, "url", urlBox.Text)
				messages.telemetry = ok and { "URL saved. Reports stay off until you turn them on below.", false } or { tostring(why), true }
				drafts.telemetryUrl = nil
				render()
			end, theme.Accent)
			local msg = messages.telemetry
			b.text(telemetryCard, msg and msg[1] or "", UDim2.new(1, -24, 0, 14), UDim2.fromOffset(12, 60), msg and msg[2] and (theme.Danger or theme.Warning) or theme.Muted, 9)
			b.toggleRow(telemetryCard, 80, "Send security reports", cfg.Telemetry.UrlValid and ("To " .. tostring(preview.Destination) .. ". A failure never changes a decision.") or "Needs a valid Discord webhook URL first.", cfg.Telemetry.Enabled, function(value)
				local ok, why = Config.SetTelemetry(state, "enabled", value)
				if not ok then messages.telemetry = { tostring(why), true } end
				render()
			end)
			b.toggleRow(telemetryCard, 130, "Include the host name", "Off by default. Source text and full URLs are never sent.", cfg.Telemetry.IncludeHost, function(value) Config.SetTelemetry(state, "includeHost", value); render() end)
			b.text(telemetryCard, previewText, UDim2.new(1, -24, 0, previewHeight), UDim2.fromOffset(12, 184), theme.Faint, 9, true)
		end)
	end

	render()
	return order + 1
end

return Panel
