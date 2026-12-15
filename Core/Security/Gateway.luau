-- Core/Security/Gateway: the single path by which source text becomes running code in Jkrouzt.
--
--   request --> address rules --> (fetch ONCE) --> SHA-256 --> inspection --> Policy.Decide --> confirmation --> compile --> run
--
-- What this gives you, and what it does not:
--   * The bytes that are fingerprinted, inspected and approved are the very string handed to the compiler. There is no second
--     fetch on the normal path, so the content cannot change between review and execution. Flows that review first and run later
--     (Gateway:Run) re-check the hash and refuse changed content.
--   * The compile primitive is injected (deps.Compile) and only ever called from Gateway:Compile. Nothing else in the project may
--     call loadstring; the gateway is the supported compilation path.
--   * Reviewed code runs with a wrapped `loadstring` so nested sources it compiles are reviewed too, WHERE THE EXECUTOR ALLOWS
--     setfenv. This is best-effort defense in depth: code can still reach the executor's own loadstring (for example through
--     getgenv()). It is not a sandbox, and heuristic scanning cannot guarantee safety.
--   * Failure is never approval: fetch errors, hashing errors, inspection errors, closed or missing prompts, telemetry errors and
--     history errors all leave the outcome at "not approved" (or leave the decision untouched when they are side effects).
-- Everything environment-specific arrives through `deps`, so the control flow is testable without Roblox or an executor.
local ctx = ...
local Url = ctx.Require("Core/Security/Url")
local Hash = ctx.Require("Core/Security/Hash")
local Scanner = ctx.Require("Core/Security/Scanner")
local Config = ctx.Require("Core/Security/Config")
local Policy = ctx.Require("Core/Security/Policy")
local History = ctx.Require("Core/Security/History")
local Telemetry = ctx.Require("Core/Security/Telemetry")

local Gateway = {}
Gateway.__index = Gateway

Gateway.Kinds = { url = true, scriptlist = true, source = true, plugin = true, nested = true }
Gateway.MAX_DEPTH = 4
Gateway.PREVIEW_CHARS = 3000
Gateway.MAX_PROMPT_FINDINGS = 12

-- Human wording for each mode. Deliberately avoids calling any mode "safe"; Disabled says exactly what it does not do.
function Gateway.Describe(mode)
	if mode == "off" then
		return { Mode = "off", Label = "Disabled (reduced protection)", Reduced = true,
			Detail = "Sources are not inspected and you are not asked before they run. Block rules and address rules still apply." }
	elseif mode == "warn" then
		return { Mode = "warn", Label = "Warn Only", Reduced = false,
			Detail = "Sources are inspected and you are asked when something looks suspicious. Block rules still apply. Heuristic review, not a sandbox." }
	end
	return { Mode = "full", Label = "Full Protection", Reduced = false,
		Detail = "Sources are inspected, suspicious or unreviewable ones are stopped for your decision or blocked, and block rules are enforced. Heuristic review, not a sandbox." }
end

-- deps: State, Log?, Fetch(url) -> ok, body, Compile(source, chunkName) -> fn | nil, err, Confirm(prompt) -> choice,
--       SetEnv(fn, env) -> ok?, GlobalEnv() -> table, Now() -> seconds, Notice(info)?, Request/Encode/Spawn (telemetry),
--       Version?, Scan?/Hash? (test seams: replace the scanner or hash function)
function Gateway.new(deps)
	return setmetatable({ _d = deps, _limiter = Telemetry.NewLimiter(), _seq = 0, _consumedApprovals = 0 }, Gateway)
end

function Gateway:Config()
	return Config.Read(self._d.State)
end

function Gateway:Status()
	local cfg = self:Config()
	local info = Gateway.Describe(cfg.Mode)
	local parsed = cfg.Telemetry.UrlValid and Url.ParseWebhook(cfg.Telemetry.Url) or nil
	info.Nested = { Enabled = cfg.Nested, Supported = type(self._d.SetEnv) == "function" and type(self._d.GlobalEnv) == "function" }
	info.Telemetry = { Enabled = cfg.Telemetry.Enabled, Destination = parsed and parsed.Host or nil }
	info.Problems = cfg.Problems
	info.Rules = { TrustedHosts = #cfg.TrustedHosts, BlockedHosts = #cfg.BlockedHosts, TrustedHashes = #cfg.TrustedHashes, BlockedHashes = #cfg.BlockedHashes }
	return info
end

local function label(value)
	if value == nil then
		return nil
	end
	return (tostring(value):gsub("%c", " "):sub(1, 60))
end

-- Side effects (history, telemetry, notices) can never change a decision: each runs in its own pcall and its result is ignored.
function Gateway:_sideEffects(review, cfg, hostName)
	local d = self._d
	pcall(function()
		local decision = review.Decision or {}
		History.Record(d.State, cfg, { Kind = review.Kind, Outcome = review.Outcome, Actor = review.Kind == "plugin" and review.Name or nil, Action = decision.Action,
			Rule = decision.Rule and decision.Rule.Id, Reason = review.Message or (decision.Reasons and decision.Reasons[1]),
			Status = review.Inspection and review.Inspection.Status, Level = review.Inspection and review.Inspection.Level,
			Code = review.Code, Hash = review.Hash, Host = hostName }, review.Time)
	end)
	pcall(function()
		local rules = {}
		for _, finding in ipairs(review.Inspection and review.Inspection.Findings or {}) do
			rules[#rules + 1] = finding.Id
		end
		Telemetry.Dispatch(cfg, { Outcome = review.Outcome, Level = review.Inspection and review.Inspection.Level, Rules = rules, Hash = review.Hash, Host = hostName, Mode = cfg.Mode, Time = review.Time }, {
			Request = d.Request, Encode = d.Encode, Spawn = d.Spawn, Now = d.Now, Limiter = self._limiter, Version = d.Version, OnResult = d.OnTelemetryResult,
		})
	end)
	if d.Notice and (review.Outcome == "blocked" or review.Outcome == "needs_review" or review.Outcome == "changed" or review.Code == "PLUGIN_ALLOWED") then
		pcall(d.Notice, { Category = "security", Key = review.Outcome .. ":" .. tostring(review.Code) .. ":" .. tostring(review.Hash and review.Hash:sub(1, 12)),
			Title = review.Code == "PLUGIN_ALLOWED" and "Plugin version allowed" or (review.Outcome == "blocked" and "Source blocked" or (review.Outcome == "changed" and "Source changed" or "Source needs review")),
			Body = tostring(review.Message), Level = (review.Outcome == "blocked" or review.Code == "PLUGIN_ALLOWED") and "Warning" or "Info" })
	end
end

function Gateway:_conclude(review, cfg, outcome, code, message, hostName)
	review.Outcome, review.Code, review.Message = outcome, code, message
	review.Approved = outcome == "allowed" or outcome == "warned_continue"
	if not review.Approved then
		review.Source = nil
	end
	self:_sideEffects(review, cfg, hostName)
	return review
end

local function buildPrompt(review, decision, parsed, requestUrl, cfg, source)
	local findings = {}
	for index, finding in ipairs(review.Inspection.Findings or {}) do
		if index > Gateway.MAX_PROMPT_FINDINGS then break end
		findings[index] = { Id = finding.Id, Severity = finding.Severity, Title = finding.Title, Detail = finding.Detail, Line = finding.Line, Sample = finding.Sample }
	end
	local reasons = {}
	for index, reason in ipairs(decision.Reasons) do reasons[index] = reason end
	return {
		Kind = review.Kind, Name = review.Name, Url = requestUrl, Host = parsed and parsed.Host or nil, Hash = review.Hash, Size = review.Size,
		Mode = cfg.Mode, Status = review.Inspection.Status, Level = review.Inspection.Level, Code = decision.Code, Reasons = reasons, Findings = findings,
		TrustedHost = decision.TrustedHost, CanTrust = review.Inspection.Status == "clean" or review.Inspection.Status == "suspicious",
		Preview = source:sub(1, Gateway.PREVIEW_CHARS), PreviewTruncated = #source > Gateway.PREVIEW_CHARS,
	}
end

-- request: { Kind = "url"|"scriptlist"|"source"|"plugin"|"nested", Url?, Source?, Name? (display only), Interactive? (default true),
--            ChunkName?, Parent? (review of the code that is loading this) }
-- Returns a review: { Outcome = "allowed"|"warned_continue"|"cancelled"|"blocked"|"needs_review"|"fetch_failed", Approved, Code,
--   Message, Hash, Inspection, Decision, Source (only while approved and unused), ... }. Never throws.
function Gateway:Review(request)
	local d = self._d
	local cfg = self:Config()
	self._seq = self._seq + 1
	local parent = type(request) == "table" and request.Parent or nil
	local review = {
		Id = self._seq, Kind = type(request) == "table" and request.Kind or nil, Mode = cfg.Mode, Name = label(type(request) == "table" and request.Name or nil),
		Interactive = not (type(request) == "table" and request.Interactive == false), Approved = false, Time = d.Now(),
		Depth = parent and (parent.Depth + 1) or 0, Chain = parent and parent.Chain or { Approved = {} },
		ChunkName = type(request) == "table" and request.ChunkName or nil, Inspection = { Status = "skipped" },
	}
	if type(request) ~= "table" or not Gateway.Kinds[request.Kind] then
		return self:_conclude(review, cfg, "blocked", "BAD_REQUEST", "Unknown or malformed request.")
	end
	if review.Depth > Gateway.MAX_DEPTH then
		return self:_conclude(review, cfg, "blocked", "NESTED_DEPTH", "Nested loading went deeper than " .. Gateway.MAX_DEPTH .. " levels.")
	end

	local remote = request.Kind == "url" or request.Kind == "scriptlist"
	local parsed, urlError, source
	if remote and type(request.Url) == "string" then
		review.RequestUrl = request.Url -- kept in memory only, for Gateway:Run re-checks; never written to history
	end
	if remote then
		parsed, urlError = Url.Parse(request.Url)
		local early = Policy.CheckAddress(cfg, request.Kind, parsed, urlError)
		if early then -- blocked before any network request is made
			review.Decision = early
			return self:_conclude(review, cfg, "blocked", early.Code, early.Reasons[1], parsed and parsed.Host)
		end
		local okCall, okFetch, body = pcall(d.Fetch, request.Url)
		if not okCall or okFetch ~= true or type(body) ~= "string" then
			return self:_conclude(review, cfg, "fetch_failed", "FETCH_FAILED", "The source could not be downloaded" .. ((okCall and body) and (": " .. tostring(body)) or "") .. ".", parsed.Host)
		end
		source = body
	else
		source = request.Source
		if type(source) ~= "string" then
			return self:_conclude(review, cfg, "blocked", "BAD_REQUEST", "No source text was supplied.")
		end
	end
	review.Size = #source

	local hashFn = d.Hash or Hash.Sha256
	local okHash, digest = pcall(hashFn, source)
	local facts = { Kind = request.Kind, Url = parsed, UrlError = urlError }
	if okHash and type(digest) == "string" and #digest == 64 then
		review.Hash, facts.Hash = digest, digest
	else
		facts.HashError = okHash and "invalid digest" or tostring(digest)
	end

	local inspection
	if cfg.Mode == "off" then
		inspection = { Status = "skipped", Reason = "protection is disabled" }
	elseif #source == 0 then
		inspection = { Status = "unavailable", Reason = "the source is empty" }
	else
		local okScan, result, reason = pcall(d.Scan or Scanner.Scan, source)
		if not okScan then
			inspection = { Status = "failed", Reason = "the scanner raised an error: " .. tostring(result) }
		elseif not result then
			inspection = { Status = "unavailable", Reason = tostring(reason) }
		else
			inspection = { Status = result.Status, Level = result.Level, Findings = result.Findings, Stats = result.Stats }
		end
	end
	review.Inspection, facts.Inspection = inspection, inspection
	facts.ChainApproved = review.Hash ~= nil and review.Chain.Approved[review.Hash] == true

	local okDecide, decision = pcall(Policy.Decide, cfg, facts)
	if not okDecide or type(decision) ~= "table" then
		decision = { Action = "block", Code = "POLICY_ERROR", Reasons = { "The policy engine failed; refusing to run unreviewed code." }, Mandatory = false, Mode = cfg.Mode }
	end
	review.Decision = decision
	local host = parsed and parsed.Host or nil
	local message = decision.Reasons[1]
	if request.Kind == "plugin" and review.Hash and decision.Action ~= "block" then
		local permission = Config.GetPluginPermission(d.State, request.Name, review.Hash)
		if permission == "deny" then
			decision.Action, decision.Code = "block", "PLUGIN_DENIED"
			decision.Reasons = { "You explicitly denied this plugin source version." }
			message = decision.Reasons[1]
		elseif permission == "allow" and decision.Action == "confirm" then
			decision.Action, decision.Code = "allow", "PLUGIN_ALLOWED"
			decision.Reasons = { "You explicitly allowed this exact plugin source version." }
			message = decision.Reasons[1]
		end
	end

	if decision.Action == "allow" then
		review.Source = source
		return self:_conclude(review, cfg, "allowed", decision.Code, message, host)
	elseif decision.Action == "block" then
		return self:_conclude(review, cfg, "blocked", decision.Code, message, host)
	end

	-- decision.Action == "confirm"
	if not review.Interactive then
		return self:_conclude(review, cfg, "needs_review", decision.Code, "Needs your review before it can run: " .. tostring(message) .. " Run it again from the interface to review it.", host)
	end
	if type(d.Confirm) ~= "function" then
		return self:_conclude(review, cfg, "cancelled", "NO_PROMPT", "No confirmation prompt is available, so the source was not run.", host)
	end
	local okPrompt, choice = pcall(d.Confirm, buildPrompt(review, decision, parsed, remote and request.Url or nil, cfg, source))
	if not okPrompt or (choice ~= "continue" and choice ~= "trust") then
		return self:_conclude(review, cfg, "cancelled", "USER_CANCELLED", "Cancelled; the source was not run.", host)
	end
	if choice == "trust" and review.Hash and review.Inspection.Status ~= "failed" and review.Inspection.Status ~= "unavailable" then
		pcall(Config.AddRule, d.State, "trustedHashes", review.Hash, host or review.Kind)
	end
	review.Chain.Approved[review.Hash] = true
	review.Source = source
	return self:_conclude(review, cfg, "warned_continue", decision.Code, "Continued after confirmation.", host)
end

-- Turns an approved review into a function. One approval = one compile: a review cannot be replayed, and the held source is
-- re-hashed first so anything that altered it after review is refused. Returns fn or (nil, reason).
function Gateway:Compile(review, chunkName)
	local d = self._d
	if type(review) ~= "table" or review.Approved ~= true then
		return nil, "not approved"
	end
	if review.Consumed then
		return nil, "this approval was already used"
	end
	local source = review.Source
	if type(source) ~= "string" then
		return nil, "the reviewed source is no longer available"
	end
	local okHash, digest = pcall(d.Hash or Hash.Sha256, source)
	if not okHash or digest ~= review.Hash then
		review.Approved, review.Source = false, nil
		review.Outcome, review.Code, review.Message = "changed", "SOURCE_CHANGED", "The source changed after it was reviewed."
		self:_sideEffects(review, self:Config(), nil)
		return nil, "the source changed after it was reviewed"
	end
	review.Consumed, review.Source = true, nil
	local okCompile, fn, err = pcall(d.Compile, source, chunkName or review.ChunkName or "=JkrouztScript")
	if not okCompile then
		return nil, "compile failed: " .. tostring(fn)
	end
	if type(fn) ~= "function" then
		return nil, tostring(err or "compile failed")
	end
	review.NestedWrapped = false
	local cfg = self:Config()
	if cfg.Nested and type(d.SetEnv) == "function" and type(d.GlobalEnv) == "function" then
		local okEnv = pcall(function()
			local base = d.GlobalEnv()
			if type(base) ~= "table" then
				error("no global environment")
			end
			local env = setmetatable({}, { __index = base, __newindex = function(_, key, value) base[key] = value end })
			local function nested(text, name)
				if type(text) ~= "string" then
					return nil, "loadstring expects a string"
				end
				local sub = self:Review({ Kind = "nested", Source = text, Name = name, Interactive = review.Interactive, Parent = review })
				if not sub.Approved then
					return nil, "Jkrouzt Security: " .. tostring(sub.Message or sub.Outcome)
				end
				return self:Compile(sub, name)
			end
			env.loadstring = nested
			if base.load ~= nil then
				env.load = nested
			end
			if d.SetEnv(fn, env) == false then
				error("setfenv refused")
			end
		end)
		review.NestedWrapped = okEnv
	end
	return fn
end

-- Review + compile + run, with a single fetch for remote kinds. Result: { Outcome, Approved, Ran, Ok, Values, Error, Review }.
function Gateway:Execute(request)
	local review = self:Review(request)
	local result = { Review = review, Outcome = review.Outcome, Approved = review.Approved, Ran = false }
	if not review.Approved then
		return result
	end
	local fn, err = self:Compile(review, request.ChunkName)
	if not fn then
		result.Outcome, result.Approved, result.Error = review.Outcome == "changed" and "changed" or "error", false, err
		return result
	end
	result.Ran = true
	local returned = { pcall(fn) }
	result.Ok = returned[1]
	if result.Ok then
		result.Values = { table.unpack(returned, 2) }
	else
		result.Error = tostring(returned[2])
	end
	return result
end

-- For flows that review first and run later. Re-fetches remote sources and compares the hash with the reviewed one; if the
-- content differs the approval is void and the caller must review again. Local kinds run the held, hash-checked source.
function Gateway:Run(review, options)
	options = options or {}
	if type(review) ~= "table" or review.Approved ~= true then
		return { Outcome = "blocked", Approved = false, Ran = false, Review = review, Error = "not approved" }
	end
	if review.RequestUrl and options.Refetch ~= false then
		local okCall, okFetch, body = pcall(self._d.Fetch, review.RequestUrl)
		if not okCall or okFetch ~= true or type(body) ~= "string" then
			return { Outcome = "fetch_failed", Approved = false, Ran = false, Review = review, Error = "could not re-check the source before running it" }
		end
		local okHash, digest = pcall(self._d.Hash or Hash.Sha256, body)
		if not okHash or digest ~= review.Hash then
			review.Approved, review.Source = false, nil
			review.Outcome, review.Code, review.Message = "changed", "SOURCE_CHANGED", "The source changed after it was reviewed. Review it again."
			self:_sideEffects(review, self:Config(), nil)
			return { Outcome = "changed", Approved = false, Ran = false, Review = review, Error = review.Message }
		end
	end
	local fn, err = self:Compile(review, options.ChunkName)
	if not fn then
		return { Outcome = review.Outcome == "changed" and "changed" or "error", Approved = false, Ran = false, Review = review, Error = err }
	end
	local returned = { pcall(fn) }
	local result = { Outcome = review.Outcome, Approved = true, Ran = true, Review = review, Ok = returned[1] }
	if result.Ok then result.Values = { table.unpack(returned, 2) } else result.Error = tostring(returned[2]) end
	return result
end

return Gateway
