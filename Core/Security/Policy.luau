-- Core/Security/Policy: the decision engine. Pure function of (configuration, facts about one request) -> decision.
-- It performs no I/O and shows nothing; the Gateway gathers the facts and acts on the decision.
--
-- RULE PRECEDENCE (first match wins; the order is part of the contract and is covered by tests):
--   1. Address rules (remote sources): unparseable / credential-bearing / non-https addresses are blocked.   MANDATORY, every mode
--   2. Block rules: a blocked hash, then a blocked host.                                                      MANDATORY, every mode
--      (an unusable fingerprint also blocks: block rules cannot be checked without one)
--   3. Mode "off": allow without inspection or prompt. Reduced protection; steps 1-2 above still applied.
--   4. Trusted hash (the user trusted these exact bytes) or already approved earlier in the same execution chain: allow.
--   5. Inspection could not run or failed: Full blocks, Warn Only asks. Never treated as approval.
--   6. Suspicious findings: Full blocks high-severity findings if "block high risk" is on, otherwise asks. Warn Only asks.
--   7. Clean: address risks (raw IP, punycode, odd port, ambiguous path) ask in Full and Warn Only; in Full, a host that is not on
--      the trusted list asks; otherwise allow.
-- A trusted HOST never suppresses a finding and never overrides a block rule. Trust is a signal, not a guarantee.
local ctx = ...
local Url = ctx.Require("Core/Security/Url")

local Policy = {}

local function matchHash(rules, hash)
	for _, rule in ipairs(rules) do
		if rule.Hash == hash then
			return rule
		end
	end
	return nil
end

local function matchHost(rules, host)
	for _, rule in ipairs(rules) do
		if Url.HostMatches(host, rule.Host, rule.Sub) then
			return rule
		end
	end
	return nil
end
Policy.MatchHost, Policy.MatchHash = matchHost, matchHash

-- Pre-fetch gate: rules 1 and 2 (host part) of the precedence list, evaluated BEFORE any network request so that an unacceptable
-- or blocked address is never even contacted. Returns a block decision, or nil to continue. Non-remote kinds always pass.
function Policy.CheckAddress(cfg, kind, url, urlError)
	if kind ~= "url" and kind ~= "scriptlist" then
		return nil
	end
	local decision = { Action = "block", Mandatory = true, TrustedHost = false, Mode = cfg.Mode, Reasons = {} }
	if not url then
		decision.Code, decision.Reasons[1] = "URL_REJECTED", "The address cannot be accepted: " .. tostring(urlError or "invalid URL") .. "."
		return decision
	end
	if url.Scheme ~= "https" then
		decision.Code, decision.Reasons[1] = "URL_NOT_HTTPS", "Only https:// sources are accepted; plain http can be altered in transit."
		return decision
	end
	local rule = matchHost(cfg.BlockedHosts, url.Host)
	if rule then
		decision.Code, decision.Rule, decision.Reasons[1] = "BLOCKED_HOST", rule, "The host " .. url.Host .. " matches a block rule."
		return decision
	end
	return nil
end

-- cfg: Config.Read result.
-- facts: { Kind = "url"|"scriptlist"|"source"|"plugin"|"nested", Url = parsed url or nil, UrlError = string?,
--          Hash = hex or nil, HashError = string?, Inspection = { Status = "clean"|"suspicious"|"failed"|"unavailable"|"skipped",
--          Level, Findings, Reason }, ChainApproved = bool }
-- returns { Action = "allow"|"confirm"|"block", Code, Mandatory, Reasons = {...}, Rule?, TrustedHost, Mode }
function Policy.Decide(cfg, facts)
	local reasons = {}
	local decision = { Reasons = reasons, Mandatory = false, TrustedHost = false, Mode = cfg.Mode }
	local function finish(action, code, mandatory, reason)
		decision.Action, decision.Code, decision.Mandatory = action, code, mandatory == true
		if reason then
			table.insert(reasons, 1, reason)
		end
		return decision
	end
	local remote = facts.Kind == "url" or facts.Kind == "scriptlist"

	-- 1. address rules
	if remote then
		if not facts.Url then
			return finish("block", "URL_REJECTED", true, "The address cannot be accepted: " .. tostring(facts.UrlError or "invalid URL") .. ".")
		end
		if facts.Url.Scheme ~= "https" then
			return finish("block", "URL_NOT_HTTPS", true, "Only https:// sources are accepted; plain http can be altered in transit.")
		end
	end

	-- 2. block rules (hash first: it identifies the exact content, then the host)
	if facts.Hash then
		local rule = matchHash(cfg.BlockedHashes, facts.Hash)
		if rule then
			decision.Rule = rule
			return finish("block", "BLOCKED_HASH", true, "This exact source is on your block list.")
		end
	else
		return finish("block", "HASH_UNAVAILABLE", true, "The source could not be fingerprinted (" .. tostring(facts.HashError or "unknown error") .. "), so block rules cannot be checked.")
	end
	if remote then
		local rule = matchHost(cfg.BlockedHosts, facts.Url.Host)
		if rule then
			decision.Rule = rule
			return finish("block", "BLOCKED_HOST", true, "The host " .. facts.Url.Host .. " matches a block rule.")
		end
	end

	-- 3. disabled
	if cfg.Mode == "off" then
		return finish("allow", "DISABLED", false, "Protection is disabled: this source was not inspected and you were not asked.")
	end

	-- 4. trust of exact content
	if matchHash(cfg.TrustedHashes, facts.Hash) then
		return finish("allow", "TRUSTED_HASH", false, "You previously trusted this exact source (hash match).")
	end
	if facts.ChainApproved then
		return finish("allow", "CHAIN_APPROVED", false, "This exact source was already approved earlier in this run.")
	end

	local trustedHost = remote and matchHost(cfg.TrustedHosts, facts.Url.Host) ~= nil
	decision.TrustedHost = trustedHost
	local inspection = facts.Inspection or { Status = "unavailable", Reason = "no inspection result" }

	-- 5. inspection did not produce a verdict
	if inspection.Status ~= "clean" and inspection.Status ~= "suspicious" then
		table.insert(reasons, "The source could not be reviewed: " .. tostring(inspection.Reason or inspection.Status) .. ".")
		if cfg.Mode == "full" then
			return finish("block", "INSPECTION_FAILED", false, "Full Protection does not run code it could not review. Switch to Warn Only to decide manually.")
		end
		return finish("confirm", "INSPECTION_FAILED", false, "Unreviewed source: running it means trusting it without any inspection.")
	end

	-- 6. suspicious
	if inspection.Status == "suspicious" then
		for _, finding in ipairs(inspection.Findings or {}) do
			if finding.Severity ~= "low" and finding.Severity ~= "info" then
				table.insert(reasons, string.upper(finding.Severity) .. ": " .. finding.Title .. (finding.Line and (" (line " .. finding.Line .. ")") or ""))
			end
		end
		if trustedHost then
			table.insert(reasons, "The host is on your trusted list, but trust does not remove these indicators.")
		end
		if cfg.Mode == "full" and cfg.BlockHighRisk and inspection.Level == "high" then
			return finish("block", "HIGH_RISK_BLOCK", false, "High-severity indicators found and 'block high risk' is on.")
		end
		return finish("confirm", "SUSPICIOUS", false, "Heuristic indicators were found. They are signals, not proof of harm.")
	end

	-- 7. clean
	if remote then
		local url = facts.Url
		local risks = {}
		if url.IsIp then risks[#risks + 1] = "The address is a raw IP, not a named host." end
		if url.Punycode then risks[#risks + 1] = "The host uses punycode and may be a look-alike of another name." end
		if url.Port and url.Port ~= 443 then risks[#risks + 1] = "The address uses a non-standard port (" .. url.Port .. ")." end
		if url.Ambiguous then risks[#risks + 1] = "The path contains encoded slashes and is ambiguous." end
		if #risks > 0 then
			for _, risk in ipairs(risks) do table.insert(reasons, risk) end
			return finish("confirm", "ADDRESS_RISK", false, "The address has unusual features.")
		end
		if cfg.Mode == "full" and not trustedHost then
			return finish("confirm", "UNTRUSTED_HOST", false, "No indicators found, but " .. url.Host .. " is not on your trusted list.")
		end
		return finish("allow", trustedHost and "CLEAN_TRUSTED_HOST" or "CLEAN", false, nil)
	end
	return finish("allow", "CLEAN", false, nil)
end

return Policy
