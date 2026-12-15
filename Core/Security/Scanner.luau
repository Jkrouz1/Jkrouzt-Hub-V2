-- Core/Security/Scanner: heuristic review of Lua/Luau SOURCE TEXT, treated strictly as data. Nothing here compiles or runs it.
--
-- READ THIS BEFORE TRUSTING A RESULT
--   * Findings are INDICATORS from text patterns. They are not proof of malice, and an absence of findings is not proof of safety.
--     "clean" only means no indicator of medium or high severity matched.
--   * Obfuscated, encrypted or generated code defeats text scanning by design. Several rules exist exactly to notice that.
--   * This is not a sandbox, does not stop anything from running, and cannot see code a script fetches later. (The gateway's
--     nested-load wrapper reviews nested sources it can intercept; see Core/Security/Gateway.)
-- Comments are stripped before matching (so commented-out code does not alarm) but string literals are kept (so code hidden
-- inside a string, the classic loader trick, is still seen).
-- Pure Lua/Luau common subset; tested under plain Lua 5.3 in the offline development suite
local Scanner = {}

Scanner.MAX_BYTES = 512 * 1024
local SEVERITY = { info = 1, low = 2, medium = 3, high = 4 }
Scanner.Severity = SEVERITY
local LEVELS = { [0] = "none", "low", "low", "medium", "high" } -- index by max severity rank (info maps to low)

-- Replaces comments with whitespace (keeping line breaks so line numbers stay correct). Returns the text and whether it
-- could be tokenised cleanly (false for an unterminated string/comment; the text is still usable).
function Scanner.StripComments(source)
	local out, position, length, kept, clean = {}, 1, #source, 1, true
	while true do
		local start = source:find("[%-\"'%[]", position)
		if not start then
			break
		end
		local char = source:sub(start, start)
		if char == "-" then
			if source:sub(start, start + 1) == "--" then
				local level = source:match("^%[(=*)%[", start + 2)
				local finish
				if level then
					local closer = "]" .. level .. "]"
					local found = source:find(closer, start + 4 + #level, true)
					if found then
						finish = found + #closer - 1
					else
						finish, clean = length, false
					end
				else
					local newline = source:find("\n", start + 2, true)
					finish = newline and newline - 1 or length
				end
				local _, breaks = source:sub(start, finish):gsub("\n", "")
				out[#out + 1] = source:sub(kept, start - 1)
				out[#out + 1] = " " .. string.rep("\n", breaks)
				kept, position = finish + 1, finish + 1
			else
				position = start + 1
			end
		elseif char == "\"" or char == "'" then
			local cursor = start + 1
			while true do
				local stop = source:find("[\\\n" .. char .. "]", cursor)
				if not stop then
					cursor, clean = length + 1, false
					break
				end
				local found = source:sub(stop, stop)
				if found == "\\" then
					cursor = stop + 2
				elseif found == "\n" then
					cursor, clean = stop + 1, false
					break
				else
					cursor = stop + 1
					break
				end
			end
			position = cursor
		else -- "["
			local level = source:match("^%[(=*)%[", start)
			if level then
				local closer = "]" .. level .. "]"
				local found = source:find(closer, start + #level + 2, true)
				if found then
					position = found + #closer
				else
					position, clean = length + 1, false
				end
			else
				position = start + 1
			end
		end
	end
	out[#out + 1] = source:sub(kept)
	return table.concat(out), clean
end

local function lineOf(text, index)
	local _, breaks = text:sub(1, index):gsub("\n", "")
	return breaks + 1
end

local function sampleAt(text, index)
	local from = math.max(1, index - 12)
	local piece = text:sub(from, from + 70):gsub("[%c]", " ")
	return piece
end

-- count occurrences of any pattern; returns total (capped), first index
local function find(text, patterns, plain)
	local total, first = 0, nil
	for _, pattern in ipairs(patterns) do
		local cursor = 1
		while total < 1000 do
			local s, e = text:find(pattern, cursor, plain)
			if not s then
				break
			end
			total = total + 1
			if not first or s < first then
				first = s
			end
			cursor = math.max(e + 1, s + 1)
		end
	end
	return total, first
end

-- Rule table. Pattern rules run on comment-stripped text; `lower` rules run on its lower-cased copy; `plain` disables
-- pattern syntax. Composite and structural rules (obfuscation) are computed in Scan.
local RULES = {
	{ id = "EXEC_LOADSTRING", sev = "medium", cat = "execution", title = "Dynamic code execution", detail = "Compiles and runs text as code (loadstring/load).", patterns = { "%f[%w_]loadstring%f[^%w_]", "%f[%w_]load%s*%(" } },
	{ id = "EXEC_FILE", sev = "medium", cat = "execution", title = "Runs another file as code", detail = "loadfile/dofile executes a local file's contents.", patterns = { "%f[%w_]loadfile%f[^%w_]", "%f[%w_]dofile%f[^%w_]" } },
	{ id = "EXEC_REMOTE_LOAD", sev = "high", cat = "execution", title = "Loads and runs remote code", detail = "A fetched URL body is passed straight to loadstring: whatever that URL serves later will run, unseen by this review.",
		patterns = { "loadstring%s*%(%s*%(?%s*game%s*[:.]%s*[Hh]ttp[Gg]et", "loadstring%s*%(%s*[%w_%.:]*[Hh]ttp[Gg]et", "loadstring%s*%(%s*[%w_%.]*request%s*%(", "loadstring%s*%(%s*[%w_%.]*http_request" } },
	{ id = "EXEC_ASSET_REQUIRE", sev = "medium", cat = "execution", title = "Requires a module by asset id", detail = "require(<number>) loads code published to Roblox that this review cannot see.", patterns = { "%f[%w_]require%s*%(%s*%d+%s*%)" } },
	{ id = "EXEC_ASSET_LOAD", sev = "medium", cat = "execution", title = "Loads external assets/models", detail = "GetObjects/LoadAsset can bring in scripts this review cannot see.", patterns = { "GetObjects%s*%(", "LoadAsset%s*%(" } },
	{ id = "EXEC_INDIRECT", sev = "high", cat = "obfuscation", title = "Builds function names from strings", detail = "Looks up a global or environment entry by a string assembled at run time, a common way to hide loadstring/HttpGet.",
		patterns = { "%[%s*[\"'][%w_]+[\"']%s*%.%.", "%.%.%s*[\"'][%w_]+[\"']%s*%]", "%f[%w_]getfenv%s*%b()%s*%[", "%f[%w_]_ENV%s*%[", "%f[%w_]getgenv%s*%b()%s*%[%s*[^\"'%s]" } },
	{ id = "NET_HTTP", sev = "medium", cat = "network", title = "Network requests", detail = "Contacts a remote server (HttpGet/request/HttpService/WebSocket).",
		patterns = { "[Hh]ttp[Gg]et%w*%s*%(", "[Hh]ttp[Pp]ost%w*%s*%(", "RequestAsync%s*%(", "GetAsync%s*%(", "PostAsync%s*%(", "%f[%w_]http_request%f[^%w_]", "syn%.request", "%f[%w_]request%s*%(", "WebSocket%.connect", "http%.request" } },
	{ id = "NET_WEBHOOK", sev = "high", cat = "network", title = "Discord webhook endpoint", detail = "References a webhook URL, a frequent destination for stolen data.", lower = true, plain = true, patterns = { "discord.com/api/webhooks", "discordapp.com/api/webhooks", "/api/webhooks/" } },
	{ id = "NET_IP_URL", sev = "medium", cat = "network", title = "URL with a raw IP address", detail = "Connects to an IP address instead of a named host.", patterns = { "https?://%d+%.%d+%.%d+%.%d+" } },
	{ id = "NET_IP_LOGGER", sev = "high", cat = "network", title = "IP lookup / logging service", detail = "References a service used to look up or capture IP addresses.", lower = true, plain = true, patterns = { "iplogger", "grabify", "ipify.org", "api.ipify" } },
	{ id = "NET_PASTE", sev = "low", cat = "network", title = "Anonymous paste, shortener or tunnel host", detail = "Content from these hosts can change at any time.", lower = true, plain = true, patterns = { "pastebin.com", "hastebin", "ghostbin", "paste.ee", "bit.ly/", "tinyurl.com", "cutt.ly/", "is.gd/", "rb.gy/", "ngrok", "trycloudflare.com" } },
	{ id = "FS_READ", sev = "low", cat = "filesystem", title = "Reads files", detail = "readfile/listfiles access the executor workspace.", patterns = { "%f[%w_]readfile%s*%(", "%f[%w_]listfiles%s*%(" } },
	{ id = "FS_WRITE", sev = "medium", cat = "filesystem", title = "Writes files", detail = "writefile/appendfile/makefolder change the executor workspace.", patterns = { "%f[%w_]writefile%s*%(", "%f[%w_]appendfile%s*%(", "%f[%w_]makefolder%s*%(" } },
	{ id = "FS_DELETE", sev = "high", cat = "filesystem", title = "Deletes files or folders", detail = "delfile/delfolder remove data from the workspace.", patterns = { "%f[%w_]delfile%s*%(", "%f[%w_]delfolder%s*%(" } },
	{ id = "CRED_COOKIE", sev = "high", cat = "credentials", title = "References the Roblox session cookie", detail = ".ROBLOSECURITY grants access to the account; legitimate scripts have no need for it.", lower = true, plain = true, patterns = { "roblosecurity", "getcookie" } },
	{ id = "CRED_DEVICE", sev = "medium", cat = "credentials", title = "Reads device identifiers", detail = "Hardware/client ids can be used to track a device.", patterns = { "%f[%w_]gethwid%f[^%w_]", "GetClientId%s*%(", "RbxAnalyticsService" } },
	{ id = "PERSIST_TELEPORT", sev = "high", cat = "persistence", title = "Re-runs code after teleport", detail = "queue_on_teleport makes code run again in the next server without another confirmation.", lower = true, plain = true, patterns = { "queue_on_teleport", "queueonteleport", "queue_for_teleport" } },
	{ id = "ENV_HOOK", sev = "low", cat = "environment", title = "Hooks or patches functions", detail = "hookfunction/hookmetamethod/setreadonly alter how other code behaves.", patterns = { "%f[%w_]hookfunction%s*%(", "%f[%w_]hookmetamethod%s*%(", "%f[%w_]setreadonly%s*%(", "%f[%w_]setrawmetatable%s*%(", "%f[%w_]getrawmetatable%s*%(" } },
	{ id = "ENV_GLOBALS", sev = "low", cat = "environment", title = "Touches executor global state", detail = "getgenv/getrenv/getreg/getgc reach shared executor tables.", patterns = { "%f[%w_]getgenv%s*%(", "%f[%w_]getrenv%s*%(", "%f[%w_]getreg%s*%(", "%f[%w_]getgc%s*%(" } },
	{ id = "ENV_CLIPBOARD", sev = "low", cat = "environment", title = "Writes to the clipboard", detail = "setclipboard replaces what you last copied.", patterns = { "%f[%w_]setclipboard%s*%(", "%f[%w_]toclipboard%s*%(" } },
	{ id = "OBF_MARKER", sev = "medium", cat = "obfuscation", title = "Obfuscator signature text", detail = "Contains text left by a known obfuscator; the real logic cannot be reviewed.", lower = true, plain = true, patterns = { "luraph", "ironbrew", "moonsec", "psu obfuscator", "obfuscated by", "prometheus obfuscator", "wearedevs obfuscator" } },
}
Scanner.RuleIds = {}
for _, rule in ipairs(RULES) do
	Scanner.RuleIds[#Scanner.RuleIds + 1] = rule.id
end

-- Hub-self protection: file functions whose first literal argument mentions this project's folder.
local SELF_FUNCTIONS = { "writefile", "appendfile", "delfile", "delfolder", "makefolder", "loadfile", "dofile", "readfile" }

local function add(findings, rule, count, index, code)
	findings[#findings + 1] = {
		Id = rule.id, Severity = rule.sev, Category = rule.cat, Title = rule.title, Detail = rule.detail,
		Count = count, Line = index and lineOf(code, index) or nil, Sample = index and sampleAt(code, index) or nil,
	}
end

-- Returns { Status = "clean" | "suspicious", Level = "none"|"low"|"medium"|"high", Findings = {...}, Stats = {...} }
-- or (nil, reason) when the input cannot be inspected as text (not a string, too large, binary/bytecode).
function Scanner.Scan(source, options)
	options = options or {}
	if type(source) ~= "string" then
		return nil, "source is not text"
	end
	local limit = options.MaxBytes or Scanner.MAX_BYTES
	if #source > limit then
		return nil, "source is larger than the " .. math.floor(limit / 1024) .. " KiB inspection limit"
	end
	if source:find("\0", 1, true) or source:sub(1, 4) == "\27Lua" or source:sub(1, 1) == "\27" then
		return nil, "source is binary (bytecode or non-text data) and cannot be reviewed as text"
	end
	local code, tokenised = Scanner.StripComments(source)
	local lowered = code:lower()
	local findings, byId = {}, {}
	for _, rule in ipairs(RULES) do
		local haystack = rule.lower and lowered or code
		local count, first = find(haystack, rule.patterns, rule.plain)
		if count > 0 then
			add(findings, rule, count, first, code)
			byId[rule.id] = true
		end
	end
	-- fetch-and-run split across statements: a GET plus loadstring anywhere in the same source
	if byId.EXEC_LOADSTRING and byId.NET_HTTP and not byId.EXEC_REMOTE_LOAD then
		add(findings, { id = "EXEC_FETCH_AND_LOAD", sev = "high", cat = "execution", title = "Fetches text and compiles it", detail = "The source both downloads data and compiles code from text; check whether the download is what gets executed." }, 1, nil, code)
	end
	-- hub self-protection
	for _, fn in ipairs(SELF_FUNCTIONS) do
		local count, first = find(lowered, { fn .. "%s*%(%s*[\"'][^\"']-jkrouzt" }, false)
		if count > 0 then
			add(findings, { id = "FS_SELF", sev = "high", cat = "filesystem", title = "Touches Jkrouzt's own files", detail = "File operations targeting the hub's folder could alter its settings, plugins or security configuration." }, count, first, code)
			break
		end
	end
	-- structural obfuscation signals
	local escapes = select(2, code:gsub("\\%d%d%d", "")) + select(2, code:gsub("\\x%x%x", "")) + select(2, code:gsub("\\u{%x+}", ""))
	if escapes >= 40 then
		add(findings, { id = "OBF_ESCAPES", sev = "medium", cat = "obfuscation", title = "Heavy use of escape sequences", detail = "Many numeric/hex escapes usually mean text was encoded to hide it." }, escapes, nil, code)
	end
	local charCalls = select(2, code:gsub("string%.char%s*%(", "")) + select(2, code:gsub("utf8%.char%s*%(", ""))
	local widest = 0
	for args in code:gmatch("string%.char%s*%(([%d%s,]+)%)") do
		local commas = select(2, args:gsub(",", ""))
		if commas > widest then
			widest = commas
		end
	end
	if charCalls >= 6 or widest >= 23 then
		add(findings, { id = "OBF_CHARCHAIN", sev = "medium", cat = "obfuscation", title = "Text assembled from character codes", detail = "string.char chains rebuild strings at run time so they do not appear in the source." }, charCalls, nil, code)
	end
	local longest, lines = 0, 0
	for line in (code .. "\n"):gmatch("([^\n]*)\n") do
		lines = lines + 1
		if #line > longest then
			longest = #line
		end
	end
	if longest > 8000 then
		add(findings, { id = "OBF_LONGLINE", sev = "medium", cat = "obfuscation", title = "Extremely long line", detail = "A single line of " .. longest .. " characters is typical of minified or obfuscated code." }, 1, nil, code)
	elseif longest > 2000 and #code / math.max(lines, 1) > 400 then
		add(findings, { id = "OBF_MINIFIED", sev = "low", cat = "obfuscation", title = "Minified layout", detail = "Very long lines make the code hard to review." }, 1, nil, code)
	end
	local blob
	for token in code:gmatch("[%w%+/=]+") do
		if #token >= 300 and select(2, token:gsub("%d", "")) >= 10 and select(2, token:gsub("%u", "")) >= 10 then
			blob = (blob or 0) + 1
		end
	end
	for token in code:gmatch("%x+") do
		if #token >= 200 then
			blob = (blob or 0) + 1
		end
	end
	if blob then
		add(findings, { id = "OBF_BLOB", sev = "medium", cat = "obfuscation", title = "Large encoded data blob", detail = "A long base64/hex string may hide a payload." }, blob, nil, code)
	end
	local names, distinct = {}, 0
	for name in code:gmatch("[%a_][%w_]*") do
		if #name >= 8 and name:match("^[IlOo01_]+$") and not names[name] then
			names[name] = true
			distinct = distinct + 1
		end
	end
	if distinct >= 8 then
		add(findings, { id = "OBF_NAMES", sev = "medium", cat = "obfuscation", title = "Look-alike identifier names", detail = "Many names made only of I/l/O/0/1 are produced by obfuscators." }, distinct, nil, code)
	end

	table.sort(findings, function(a, b)
		if SEVERITY[a.Severity] ~= SEVERITY[b.Severity] then
			return SEVERITY[a.Severity] > SEVERITY[b.Severity]
		end
		return a.Id < b.Id
	end)
	local top = 0
	for _, finding in ipairs(findings) do
		top = math.max(top, SEVERITY[finding.Severity])
	end
	return {
		Status = top >= SEVERITY.medium and "suspicious" or "clean",
		Level = LEVELS[top],
		Findings = findings,
		Stats = { Bytes = #source, Lines = lines, Tokenised = tokenised },
	}
end

return Scanner
