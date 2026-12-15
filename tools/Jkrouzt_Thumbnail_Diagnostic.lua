--[[
  Jkrouzt Thumbnail Capability Diagnostic  (standalone)

  Purpose: find out what THIS executor can really do before the Script Center
  thumbnail resolver is written. It does not touch Jkrouzt Hub, does not use
  jk.Security, and never executes or logs any script source.

  What it does:
    1. Probes request / http_request, HttpGet, writefile, readfile, isfile,
       isfolder, makefolder, getcustomasset / getsynasset (+ delfile/listfiles, info only).
    2. Binary-safe file write/read round trip, then resolves a tiny embedded PNG
       through getcustomasset and shows it on screen.
    3. Queries ScriptBlox search once, reports which fields exist (image,
       game.imageUrl, game.gameId, owner, likeCount) and the URL forms / hosts seen.
    4. Downloads up to 3 ScriptBlox thumbnails (+1 Roblox game icon) with a
       500 KB cap, checks PNG/JPEG magic bytes, writes, reads back, resolves, shows.
    5. Prints a report you can copy. ImageLabel.IsLoaded is NOT used as a criterion;
       you confirm visually that the preview tiles show pictures.

  Side effects: creates folder "JkrouztDiag" with a few small files (about 1 MB
  at most). This script cannot delete them; remove the folder by hand if wanted.
]]

local DIAG_FOLDER = "JkrouztDiag"
local MAX_IMAGE_BYTES = 524288
local TIMEOUT_SECONDS = 20
local PROVIDER_ORIGIN = "https://scriptblox.com"
local SEARCH_URL = PROVIDER_ORIGIN .. "/api/script/search?q=aimbot&max=10&page=1"
local MAX_SCRIPTBLOX_IMAGES = 3

local PNG_BYTES = "\137\080\078\071\013\010\026\010\000\000\000\013\073\072\068\082\000\000\000\048\000\000\000\048\008\002\000\000\000\216\096\110\208\000\000\001\176\073\068\065\084\120\218\205\206\105\043\037\112\024\134\113\031\133\044\033\076\150\140\044\113\102\142\109\078\140\253\200\190\028\114\200\016\198\190\239\251\114\136\164\145\104\034\137\052\147\072\034\145\070\147\072\052\159\128\255\243\124\009\227\197\185\191\195\125\213\245\254\231\241\070\150\199\251\158\255\212\235\089\189\159\212\231\081\125\031\212\239\094\253\239\052\224\175\006\222\106\208\031\013\190\209\144\107\253\112\165\161\151\026\118\161\225\231\026\113\166\145\167\242\241\068\162\142\037\250\072\098\126\075\236\047\137\059\148\248\003\073\216\023\203\158\124\222\021\235\142\036\110\075\210\079\073\217\146\212\077\249\178\033\182\117\073\251\033\233\107\230\235\170\201\092\049\089\203\038\123\201\228\184\076\222\130\177\207\153\252\025\083\048\109\220\032\018\077\225\036\064\036\154\162\113\128\072\052\197\163\000\145\104\074\071\000\034\209\148\013\001\068\162\041\031\000\136\068\083\209\015\016\137\198\209\011\016\137\166\170\027\032\018\077\117\231\171\027\068\162\169\233\000\136\068\227\108\003\136\068\083\251\029\032\018\077\093\011\064\036\154\250\038\128\072\052\223\026\001\034\209\052\052\000\068\162\105\172\007\136\068\211\084\007\016\137\166\217\009\016\137\166\165\006\032\018\077\107\053\064\036\154\054\007\064\036\154\246\074\128\072\052\029\229\000\145\104\186\074\001\034\209\116\151\000\068\162\233\041\002\136\068\211\087\240\226\006\145\104\250\243\001\034\209\012\216\001\034\209\012\230\002\068\162\025\206\006\136\068\051\146\005\016\137\102\052\003\032\018\205\088\058\064\036\154\137\052\128\072\052\147\054\128\072\052\083\169\000\145\104\102\146\001\034\209\204\038\001\068\162\153\179\002\068\162\153\255\004\016\137\198\101\001\136\068\179\024\015\016\085\255\001\197\128\021\110\184\101\190\204\000\000\000\000\073\069\078\068\174\066\096\130"

local lines = {}
local results = {}
local ui = {}

------------------------------------------------------------------ logging
local function log(fmt, ...)
	local s = fmt
	if select("#", ...) > 0 then
		local ok, out = pcall(string.format, fmt, ...)
		s = ok and out or fmt
	end
	lines[#lines + 1] = s
	pcall(print, "[JkDiag] " .. s)
	if ui.refresh then
		pcall(ui.refresh)
	end
end

local function verdict(key, status, detail)
	results[#results + 1] = { key = key, status = status, detail = detail or "" }
	log("[%s] %s %s", status, key, detail and ("- " .. detail) or "")
end

local function truncate(s, n)
	s = tostring(s)
	if #s > n then
		return s:sub(1, n) .. "..."
	end
	return s
end

------------------------------------------------------------------ UI
local function buildUI()
	local Players = game:GetService("Players")
	local gui = Instance.new("ScreenGui")
	gui.Name = "JkrouztThumbDiag"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000

	local parent
	local okH, hui = pcall(function()
		return gethui and gethui()
	end)
	if okH and typeof(hui) == "Instance" then
		parent = hui
	end
	if not parent then
		local okC, cg = pcall(function()
			return game:GetService("CoreGui")
		end)
		if okC then
			parent = cg
		end
	end
	local placed = false
	if parent then
		placed = pcall(function()
			gui.Parent = parent
		end) and gui.Parent ~= nil
	end
	if not placed then
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end

	local main = Instance.new("Frame")
	main.AnchorPoint = Vector2.new(0.5, 0.5)
	main.Position = UDim2.fromScale(0.5, 0.5)
	main.Size = UDim2.fromScale(0.94, 0.9)
	main.BackgroundColor3 = Color3.fromRGB(10, 14, 32)
	main.BorderSizePixel = 0
	main.Parent = gui
	local cons = Instance.new("UISizeConstraint")
	cons.MaxSize = Vector2.new(560, 660)
	cons.Parent = main
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = main
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(40, 220, 230)
	stroke.Thickness = 1.5
	stroke.Parent = main

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(12, 8)
	title.Size = UDim2.new(1, -24, 0, 22)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 15
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(230, 245, 255)
	title.Text = "Jkrouzt Thumbnail Diagnostic"
	title.Parent = main

	local previews = Instance.new("Frame")
	previews.BackgroundTransparency = 1
	previews.Position = UDim2.fromOffset(12, 34)
	previews.Size = UDim2.new(1, -24, 0, 104)
	previews.Parent = main
	local pl = Instance.new("UIListLayout")
	pl.FillDirection = Enum.FillDirection.Horizontal
	pl.Padding = UDim.new(0, 6)
	pl.Parent = previews

	local scroll = Instance.new("ScrollingFrame")
	scroll.Position = UDim2.fromOffset(12, 144)
	scroll.Size = UDim2.new(1, -24, 1, -144 - 52)
	scroll.BackgroundColor3 = Color3.fromRGB(6, 9, 22)
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.CanvasSize = UDim2.new()
	scroll.Parent = main
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0, 8)
	sc.Parent = scroll

	local box = Instance.new("TextBox")
	box.BackgroundTransparency = 1
	box.Size = UDim2.new(1, -10, 0, 0)
	box.Position = UDim2.fromOffset(5, 4)
	box.AutomaticSize = Enum.AutomaticSize.Y
	box.MultiLine = true
	box.ClearTextOnFocus = false
	box.TextEditable = false
	box.TextWrapped = true
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextYAlignment = Enum.TextYAlignment.Top
	box.Font = Enum.Font.Code
	box.TextSize = 11
	box.TextColor3 = Color3.fromRGB(200, 225, 235)
	box.Text = ""
	box.Parent = scroll

	local function makeButton(text, xScale, xOffset, color)
		local b = Instance.new("TextButton")
		b.AnchorPoint = Vector2.new(0, 1)
		b.Position = UDim2.new(xScale, xOffset, 1, -8)
		b.Size = UDim2.new(0.5, -18, 0, 36)
		b.BackgroundColor3 = color
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamBold
		b.TextSize = 13
		b.TextColor3 = Color3.fromRGB(240, 250, 255)
		b.Text = text
		b.AutoButtonColor = true
		b.Parent = main
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 8)
		c.Parent = b
		return b
	end
	local copyBtn = makeButton("Copy report", 0, 12, Color3.fromRGB(18, 120, 140))
	local closeBtn = makeButton("Close", 0.5, 6, Color3.fromRGB(60, 40, 120))

	local function getReport()
		return table.concat(lines, "\n")
	end
	copyBtn.Activated:Connect(function()
		local clip
		for _, name in ipairs({ "setclipboard", "toclipboard" }) do
			local ok, fn = pcall(function()
				if type(getgenv) == "function" and getgenv()[name] then
					return getgenv()[name]
				end
				return getfenv(0)[name]
			end)
			if ok and type(fn) == "function" then
				clip = fn
				break
			end
		end
		if clip then
			local ok = pcall(clip, getReport())
			copyBtn.Text = ok and "Copied!" or "Copy failed"
		else
			copyBtn.Text = "No clipboard fn - select text"
			box.TextEditable = false
		end
		task.delay(1.8, function()
			copyBtn.Text = "Copy report"
		end)
	end)
	closeBtn.Activated:Connect(function()
		gui:Destroy()
	end)

	ui.refresh = function()
		box.Text = getReport()
		scroll.CanvasPosition = Vector2.new(0, 1e6)
	end
	ui.addPreview = function(label, uri)
		local tile = Instance.new("Frame")
		tile.BackgroundTransparency = 1
		tile.Size = UDim2.fromOffset(78, 102)
		tile.Parent = previews
		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromOffset(78, 78)
		img.BackgroundColor3 = Color3.fromRGB(20, 28, 54)
		img.BorderSizePixel = 0
		img.ScaleType = Enum.ScaleType.Crop
		img.Image = uri
		img.Parent = tile
		local ic = Instance.new("UICorner")
		ic.CornerRadius = UDim.new(0, 8)
		ic.Parent = img
		local cap = Instance.new("TextLabel")
		cap.BackgroundTransparency = 1
		cap.Position = UDim2.fromOffset(0, 80)
		cap.Size = UDim2.fromOffset(78, 20)
		cap.Font = Enum.Font.Gotham
		cap.TextSize = 10
		cap.TextColor3 = Color3.fromRGB(170, 210, 220)
		cap.TextTruncate = Enum.TextTruncate.AtEnd
		cap.Text = label
		cap.Parent = tile
		return img
	end
end

local okUI, uiErr = pcall(buildUI)
if not okUI then
	print("[JkDiag] UI failed (continuing in output only): " .. tostring(uiErr))
end

------------------------------------------------------------------ helpers
local function lookup(name)
	local ok, v = pcall(function()
		if type(getgenv) == "function" then
			local g = getgenv()
			if g[name] ~= nil then
				return g[name]
			end
		end
		return getfenv(0)[name]
	end)
	if ok then
		return v
	end
	return nil
end

local function lookupField(tbl, field)
	local t = lookup(tbl)
	if type(t) == "table" then
		return t[field]
	end
	return nil
end

-- run fn(...) in its own thread with a timeout; returns ok, value1, value2
local function guarded(fn, ...)
	local args = table.pack(...)
	local done, packed = false, nil
	task.spawn(function()
		packed = table.pack(pcall(fn, table.unpack(args, 1, args.n)))
		done = true
	end)
	local t0 = os.clock()
	while not done and os.clock() - t0 < TIMEOUT_SECONDS do
		task.wait(0.1)
	end
	if not done then
		return false, "timeout after " .. TIMEOUT_SECONDS .. "s"
	end
	if not packed[1] then
		return false, tostring(packed[2])
	end
	return true, packed[2], packed[3]
end

local function imageKind(b)
	if type(b) ~= "string" then
		return nil
	end
	if #b >= 8 and b:sub(1, 8) == "\137PNG\r\n\26\n" then
		return "png"
	end
	if #b >= 3 and b:sub(1, 3) == "\255\216\255" then
		return "jpeg"
	end
	if #b >= 12 and b:sub(1, 4) == "RIFF" and b:sub(9, 12) == "WEBP" then
		return "webp"
	end
	if #b >= 3 and b:sub(1, 3) == "GIF" then
		return "gif"
	end
	return nil
end

local function hashUrl(s)
	local h = 5381
	for i = 1, #s do
		h = (h * 33 + s:byte(i)) % 4294967296
	end
	return string.format("%08x", h)
end

-- classify and validate a URL string coming from a provider response
local function normalizeUrl(raw)
	local r = { Ok = false, Form = "none", Host = nil, Url = nil, Reason = nil }
	if type(raw) ~= "string" then
		r.Reason = "not a string (" .. type(raw) .. ")"
		return r
	end
	local u = raw:gsub("^%s+", ""):gsub("%s+$", "")
	if u == "" then
		r.Reason = "empty"
		return r
	end
	if u:match("^https?://") then
		r.Form = "absolute"
	elseif u:sub(1, 2) == "//" then
		u = "https:" .. u
		r.Form = "protocol-relative"
	elseif u:sub(1, 1) == "/" then
		u = PROVIDER_ORIGIN .. u
		r.Form = "root-relative"
	elseif u:match("^%a[%w+.-]*:") then
		r.Form = "other-scheme"
		r.Reason = "unsupported scheme"
		return r
	else
		u = PROVIDER_ORIGIN .. "/" .. u
		r.Form = "bare-relative"
	end
	local scheme, hostport = u:match("^(%a+)://([^/%?#]+)")
	if not scheme then
		r.Reason = "unparseable"
		return r
	end
	if hostport:find("@", 1, true) then
		r.Reason = "userinfo in URL"
		return r
	end
	local host = hostport:lower():gsub(":%d+$", "")
	r.Host = host
	if scheme ~= "https" then
		r.Reason = "not https (" .. scheme .. ")"
		return r
	end
	if host == "localhost" or not host:find("%.") or not host:match("^[%w%.%-]+$") then
		r.Reason = "bad host"
		return r
	end
	if host:match("^%d+%.%d+%.%d+%.%d+$") then
		r.Reason = "IP literal host"
		return r
	end
	r.Ok = true
	r.Url = u
	return r
end

------------------------------------------------------------------ capability probe
log("== Jkrouzt Thumbnail Diagnostic ==")
log("time: " .. tostring(os.date("%Y-%m-%d %H:%M:%S")))
do
	local ok, name, ver = pcall(function()
		if type(identifyexecutor) == "function" then
			return identifyexecutor()
		end
		return "unknown (no identifyexecutor)"
	end)
	log("executor: %s %s", tostring(ok and name or "?"), tostring(ok and ver or ""))
end

local requestFn, requestName
for _, c in ipairs({ { "request" }, { "http_request" }, { "syn", "request" }, { "fluxus", "request" }, { "http", "request" } }) do
	local fn
	if c[2] then
		fn = lookupField(c[1], c[2])
	else
		fn = lookup(c[1])
	end
	if type(fn) == "function" then
		requestFn, requestName = fn, table.concat(c, ".")
		break
	end
end

local hasHttpGet = false
pcall(function()
	hasHttpGet = type(game.HttpGet) == "function"
end)

local fs = {
	write = lookup("writefile"),
	read = lookup("readfile"),
	isfile = lookup("isfile"),
	isfolder = lookup("isfolder"),
	makefolder = lookup("makefolder"),
}
local assetName = "getcustomasset"
local getAsset = lookup("getcustomasset")
if type(getAsset) ~= "function" then
	getAsset = lookup("getsynasset")
	assetName = "getsynasset"
end
if type(getAsset) ~= "function" then
	getAsset = nil
	assetName = "none"
end
for k, v in pairs(fs) do
	if type(v) ~= "function" then
		fs[k] = nil
	end
end

log("request fn: %s", requestFn and requestName or "MISSING")
log("game:HttpGet: %s", hasHttpGet and "present" or "MISSING")
log("writefile: %s | readfile: %s | isfile: %s", fs.write and "yes" or "NO", fs.read and "yes" or "NO", fs.isfile and "yes" or "NO")
log("isfolder: %s | makefolder: %s", fs.isfolder and "yes" or "NO", fs.makefolder and "yes" or "NO")
log("asset fn: %s", assetName)
log("info only - delfile: %s | listfiles: %s", type(lookup("delfile")) == "function" and "yes" or "no", type(lookup("listfiles")) == "function" and "yes" or "no")

------------------------------------------------------------------ filesystem
local prefix = "JkrouztDiag_"
if fs.isfolder and fs.makefolder then
	local ok, exists = pcall(fs.isfolder, DIAG_FOLDER)
	if not (ok and exists) then
		pcall(fs.makefolder, DIAG_FOLDER)
		ok, exists = pcall(fs.isfolder, DIAG_FOLDER)
	end
	if ok and exists then
		prefix = DIAG_FOLDER .. "/"
		verdict("folder", "PASS", "created/found " .. DIAG_FOLDER)
	else
		verdict("folder", "FAIL", "makefolder did not produce a folder; using root-level files")
	end
else
	verdict("folder", "SKIP", "isfolder/makefolder missing; using root-level files")
end

local function roundTrip(path, bytes)
	if not fs.write then
		return false, "writefile missing"
	end
	local okW, errW = pcall(fs.write, path, bytes)
	if not okW then
		return false, "write failed: " .. tostring(errW)
	end
	local existsNote = "isfile n/a"
	if fs.isfile then
		local okE, ex = pcall(fs.isfile, path)
		existsNote = (okE and ex) and "isfile true" or "isfile FALSE"
		if not (okE and ex) then
			return false, existsNote
		end
	end
	if not fs.read then
		return false, "readfile missing (cannot verify)"
	end
	local okR, back = pcall(fs.read, path)
	if not okR then
		return false, "read failed: " .. tostring(back)
	end
	if back ~= bytes then
		return false, string.format("MISMATCH wrote %d bytes, read %s", #bytes, type(back) == "string" and (#back .. " bytes") or type(back))
	end
	return true, string.format("%d bytes identical, %s", #bytes, existsNote)
end

local function resolveAsset(path, label)
	if not getAsset then
		return nil, "no getcustomasset/getsynasset"
	end
	local ok, uri = pcall(getAsset, path)
	if not ok then
		return nil, "resolve failed: " .. tostring(uri)
	end
	if type(uri) ~= "string" or uri == "" then
		return nil, "resolve returned " .. type(uri)
	end
	return uri, truncate(uri, 70)
end

local function showPreview(label, uri)
	if not ui.addPreview then
		return
	end
	local okP, img = pcall(ui.addPreview, label, uri)
	if okP and img then
		-- secondary signal only, never the success criterion
		local status = "n/a"
		guarded(function()
			game:GetService("ContentProvider"):PreloadAsync({ img }, function(_, st)
				status = tostring(st)
			end)
		end)
		log("   preload status (informational only): %s", status)
	end
end

do
	local all = {}
	for i = 0, 255 do
		all[#all + 1] = string.char(i)
	end
	local binary = table.concat(all) .. table.concat(all):reverse()
	local ok, detail = roundTrip(prefix .. "binary_probe.bin", binary)
	verdict("binary-safe write/read (all 256 byte values)", ok and "PASS" or "FAIL", detail)

	local okP, detailP = roundTrip(prefix .. "embedded_probe.png", PNG_BYTES)
	verdict("embedded PNG write/read", okP and "PASS" or "FAIL", detailP)
	if okP then
		local uri, note = resolveAsset(prefix .. "embedded_probe.png")
		verdict("getcustomasset on embedded PNG", uri and "PASS" or "FAIL", note)
		if uri then
			showPreview("embedded", uri)
		end
	end
end

------------------------------------------------------------------ network helpers
local function header(resp, name)
	local h = type(resp) == "table" and resp.Headers
	if type(h) ~= "table" then
		return nil
	end
	for k, v in pairs(h) do
		if tostring(k):lower() == name then
			return tostring(v)
		end
	end
	return nil
end

local function httpRequest(url)
	if not requestFn then
		return false, "no request function"
	end
	local ok, resp = guarded(requestFn, { Url = url, Method = "GET" })
	if not ok then
		return false, resp
	end
	if type(resp) ~= "table" then
		return false, "response is " .. type(resp)
	end
	local status = tonumber(resp.StatusCode)
	if status and status >= 400 then
		return false, "HTTP " .. status
	end
	if type(resp.Body) ~= "string" then
		return false, "no string Body"
	end
	return true, resp.Body, { Status = status, ContentType = header(resp, "content-type") }
end

local function httpGet(url)
	if not hasHttpGet then
		return false, "no HttpGet"
	end
	return guarded(function(u)
		return game:HttpGet(u)
	end, url)
end

local function fetchText(url)
	local ok, body = httpRequest(url)
	if ok then
		return true, body, "request"
	end
	local why = tostring(body)
	local ok2, body2 = httpGet(url)
	if ok2 and type(body2) == "string" then
		return true, body2, "HttpGet"
	end
	return false, "request: " .. why .. " | HttpGet: " .. tostring(body2)
end

local observedHosts = {}
local summary = { downloads = 0, assets = 0, formsSeen = {} }

local function testDownload(label, rawUrl)
	log("")
	log("-- download: %s", label)
	log("raw: %s", truncate(rawUrl, 150))
	local n = normalizeUrl(rawUrl)
	log("form: %s | host: %s", n.Form, tostring(n.Host))
	summary.formsSeen[n.Form] = true
	if n.Host then
		observedHosts[n.Host] = true
	end
	if not n.Ok then
		verdict("url " .. label, "REJECT", n.Reason)
		return
	end

	local bodies = {}
	if requestFn then
		local ok, body, info = httpRequest(n.Url)
		if ok then
			bodies.request = body
			log("request: status %s, %d bytes, content-type %s, kind %s", tostring(info.Status), #body, tostring(info.ContentType), tostring(imageKind(body)))
		else
			log("request failed: %s", tostring(body))
		end
	end
	if hasHttpGet then
		local ok, body = httpGet(n.Url)
		if ok and type(body) == "string" then
			bodies.httpget = body
			log("HttpGet: %d bytes, kind %s", #body, tostring(imageKind(body)))
		else
			log("HttpGet failed: %s", tostring(body))
		end
	end
	if bodies.request and bodies.httpget then
		log("request vs HttpGet bodies identical: %s", tostring(bodies.request == bodies.httpget))
	end

	local body, via
	if bodies.request and imageKind(bodies.request) then
		body, via = bodies.request, "request"
	elseif bodies.httpget and imageKind(bodies.httpget) then
		body, via = bodies.httpget, "HttpGet"
	end
	if not body then
		verdict("download " .. label, "FAIL", "no body with PNG/JPEG signature (formats seen: request=" .. tostring(bodies.request and imageKind(bodies.request)) .. ", HttpGet=" .. tostring(bodies.httpget and imageKind(bodies.httpget)) .. ")")
		return
	end
	if #body > MAX_IMAGE_BYTES then
		verdict("download " .. label, "REJECT", #body .. " bytes exceeds cap " .. MAX_IMAGE_BYTES)
		return
	end
	summary.downloads = summary.downloads + 1
	local ext = imageKind(body) == "png" and "png" or "jpg"
	local path = prefix .. "dl_" .. hashUrl(n.Url) .. "." .. ext
	local okRT, detail = roundTrip(path, body)
	verdict("write/read " .. label, okRT and "PASS" or "FAIL", "via " .. via .. "; " .. detail)
	if not okRT then
		return
	end
	local uri, note = resolveAsset(path)
	verdict("getcustomasset " .. label, uri and "PASS" or "FAIL", note)
	if uri then
		summary.assets = summary.assets + 1
		showPreview(label, uri)
	end
end

------------------------------------------------------------------ ScriptBlox search
log("")
log("== ScriptBlox search ==")
local scripts = {}
do
	local ok, body, via = fetchText(SEARCH_URL)
	if not ok then
		verdict("scriptblox search", "FAIL", tostring(body))
	else
		local okJ, data = pcall(function()
			return game:GetService("HttpService"):JSONDecode(body)
		end)
		if not okJ or type(data) ~= "table" then
			verdict("scriptblox search", "FAIL", "JSON decode failed (" .. via .. ", " .. #body .. " bytes)")
		else
			local list = data.result and data.result.scripts
			if type(list) == "table" then
				scripts = list
			end
			verdict("scriptblox search", #scripts > 0 and "PASS" or "FAIL", string.format("via %s, %d results", via, #scripts))
		end
	end
end

local stats = { total = 0, image = 0, gameImageUrl = 0, gameId = 0, owner = 0, likeCount = 0, views = 0 }
local imageList, gameImageList, gameIdFirst = {}, {}, nil
for _, s in ipairs(scripts) do
	if type(s) == "table" then
		stats.total = stats.total + 1
		if type(s.image) == "string" and s.image ~= "" then
			stats.image = stats.image + 1
			imageList[#imageList + 1] = s.image
		end
		local g = s.game
		if type(g) == "table" then
			if type(g.imageUrl) == "string" and g.imageUrl ~= "" then
				stats.gameImageUrl = stats.gameImageUrl + 1
				gameImageList[#gameImageList + 1] = g.imageUrl
			end
			if g.gameId ~= nil then
				stats.gameId = stats.gameId + 1
				if not gameIdFirst and tonumber(g.gameId) then
					gameIdFirst = tonumber(g.gameId)
				end
			end
		end
		if s.owner ~= nil then
			stats.owner = stats.owner + 1
		end
		if s.likeCount ~= nil then
			stats.likeCount = stats.likeCount + 1
		end
		if s.views ~= nil then
			stats.views = stats.views + 1
		end
	end
end
log("field presence out of %d results: image=%d, game.imageUrl=%d, game.gameId=%d, owner=%d, likeCount=%d, views=%d", stats.total, stats.image, stats.gameImageUrl, stats.gameId, stats.owner, stats.likeCount, stats.views)

------------------------------------------------------------------ downloads
if stats.total > 0 then
	log("")
	log("== image downloads (max %d ScriptBlox + 1 Roblox icon) ==", MAX_SCRIPTBLOX_IMAGES)
	local sent = 0
	for i = 1, math.min(2, #imageList) do
		sent = sent + 1
		testDownload("sb image " .. i, imageList[i])
	end
	if #gameImageList > 0 and sent < MAX_SCRIPTBLOX_IMAGES then
		testDownload("sb game.imageUrl", gameImageList[1])
	end
	if #imageList == 0 and #gameImageList == 0 then
		log("no image fields present in results; nothing to download")
	end

	if gameIdFirst then
		log("")
		log("-- roblox game icon lookup (gameId %d, assumed placeId; verify from result)", gameIdFirst)
		local url = "https://thumbnails.roblox.com/v1/places/gameicons?placeIds=" .. gameIdFirst .. "&returnPolicy=PlaceHolder&size=128x128&format=Png&isCircular=false"
		local ok, body, via = fetchText(url)
		if not ok then
			verdict("roblox icon lookup", "FAIL", tostring(body))
		else
			local okJ, d = pcall(function()
				return game:GetService("HttpService"):JSONDecode(body)
			end)
			local item = okJ and type(d) == "table" and type(d.data) == "table" and d.data[1]
			if type(item) == "table" then
				verdict("roblox icon lookup", "PASS", string.format("via %s, state=%s, targetId=%s", via, tostring(item.state), tostring(item.targetId)))
				if type(item.imageUrl) == "string" then
					testDownload("roblox icon", item.imageUrl)
				end
			else
				verdict("roblox icon lookup", "FAIL", "unexpected JSON shape: " .. truncate(body, 120))
			end
		end
	end
end

------------------------------------------------------------------ summary
log("")
log("== SUMMARY ==")
local hosts = {}
for h in pairs(observedHosts) do
	hosts[#hosts + 1] = h
end
table.sort(hosts)
local forms = {}
for f in pairs(summary.formsSeen) do
	forms[#forms + 1] = f
end
table.sort(forms)
log("observed image hosts: %s", #hosts > 0 and table.concat(hosts, ", ") or "none")
log("observed URL forms: %s", #forms > 0 and table.concat(forms, ", ") or "none")
log("downloads valid: %d | assets resolved: %d", summary.downloads, summary.assets)

local missing = {}
if not (requestFn or hasHttpGet) then
	missing[#missing + 1] = "HTTP"
end
if not (fs.write and fs.read) then
	missing[#missing + 1] = "writefile/readfile"
end
if not getAsset then
	missing[#missing + 1] = "getcustomasset"
end
if #missing > 0 then
	log("THUMBNAILS: NOT possible as designed, missing: %s -> placeholder only", table.concat(missing, ", "))
elseif summary.assets > 0 then
	log("THUMBNAILS: capabilities verified in code path. CONFIRM VISUALLY that the preview tiles at the top show pictures (tell me which ones).")
else
	log("THUMBNAILS: capabilities present but no downloaded image resolved; see FAIL lines above.")
end

if fs.write then
	pcall(fs.write, prefix .. "report.txt", table.concat(lines, "\n"))
end
log("done.")
