-- UI/AssetResolver: local packaged textures/icons, with graceful fallback when executor asset APIs or files are absent.
--
-- Packaged textures use the executor workspace and getcustomasset/getsynasset through Core/Capabilities.
-- Supported Games uses the same local PNG pipeline and keeps native UI artwork as its fallback.
-- Consequences:
--   * Only formats Roblox can display are usable (PNG here). The SVG sources in Assets/Icons/SVG are NOT loadable.
--   * If the Assets folder is not in the workspace, or the executor lacks these APIs, Resolve returns nil and callers must
--     fall back (native UI/Icon drawing, a text label, or hiding the image). Nothing here ever throws.
--   * When the executor provides isfile, a candidate path is checked before getcustomasset so a missing file is reported as
--     missing instead of yielding a URI that renders as a blank image. (Assumption: isfile and getcustomasset resolve paths
--     the same way; unverified on any executor.)
-- Results (including "missing") are cached for the session so a page full of icons costs one lookup per file.
local Resolver = {}
local customAssetCapability = nil

-- Bootstrap injects the dedicated capability adapter; UI modules never probe executor globals.
function Resolver.Configure(capabilities)
	customAssetCapability = capabilities and capabilities:Get("CustomAssets") or nil
end

local cache = {}    -- relativePath -> uri (string) or false (missing)
local counters = { Resolved = 0, Missing = 0, CacheHits = 0 }
local missingPaths, missingSeen = {}, {}
local MAX_MISSING_LIST = 64

local function noteMissing(relativePath)
	counters.Missing = counters.Missing + 1
	if not missingSeen[relativePath] and #missingPaths < MAX_MISSING_LIST then
		missingSeen[relativePath] = true
		missingPaths[#missingPaths + 1] = relativePath
	end
end

function Resolver.Available()
	return customAssetCapability ~= nil and customAssetCapability:IsAvailable()
end

function Resolver.Resolve(relativePath)
	if type(relativePath) ~= "string" or relativePath == "" then return nil end
	local cached = cache[relativePath]
	if cached ~= nil then
		counters.CacheHits += 1
		return cached or nil
	end
	if not Resolver.Available() then return nil end
	local candidates = {
		"Jkrouzt/Assets/" .. relativePath,
		"Assets/" .. relativePath,
		relativePath,
	}
	for _, path in ipairs(candidates) do
		local ok, uri = customAssetCapability:Invoke("Resolve", path)
		if ok and type(uri) == "string" and uri ~= "" then
			cache[relativePath] = uri
			counters.Resolved += 1
			return uri
		end
	end
	cache[relativePath] = false
	noteMissing(relativePath)
	return nil
end


-- Resolve a user-supplied local image path. Remote URLs are intentionally rejected:
-- custom backgrounds are executor-local files, not arbitrary remote code/content fetches.
local customCache = {}
function Resolver.ResolveCustom(path)
	if type(path) ~= "string" then return nil end
	path = path:match("^%s*(.-)%s*$")
	if path == "" or #path > 512 or path:find("[%z\1-\31]") then return nil end
	if path:match("^https?://") or path:find("..", 1, true) then return nil end
	local extension = string.lower(path:match("%.([%w]+)$") or "")
	if extension ~= "png" and extension ~= "jpg" and extension ~= "jpeg" then return nil end
	local cached = customCache[path]
	if cached then return cached end
	local fn = assetFunction()
	if not fn then return nil end
	local exists = fileExists(path)
	if exists == false then return nil end
	local ok, uri = pcall(fn, path)
	if ok and type(uri) == "string" and uri ~= "" then
		customCache[path] = uri
		return uri
	end
	return nil
end

-- Sets the image and returns whether it loaded. color (optional Color3) tints the image through ImageColor3; the bundled icon
-- PNGs are white-on-transparent, so the tint becomes the icon's color in any theme.
function Resolver.Apply(image, relativePath, transparency, color)
	if not image then
		return false
	end
	local uri = Resolver.Resolve(relativePath)
	if not uri then
		return false
	end
	local ok = pcall(function()
		image.Image = uri
		image.ImageTransparency = transparency or 0
		if color ~= nil then
			image.ImageColor3 = color
		end
	end)
	return ok
end

-- Diagnostics: what the loader knows right now.
function Resolver.Status()
	local copy = {}
	for index, path in ipairs(missingPaths) do
		copy[index] = path
	end
	return {
		ApiAvailable = Resolver.Available(),
		Resolved = counters.Resolved,
		Missing = counters.Missing,
		CacheHits = counters.CacheHits,
		MissingPaths = copy,
	}
end

-- Forget cached lookups (and diagnostics), e.g. after the user installs the Assets folder.
function Resolver.ClearCache()
	cache = {}
	customCache = {}
	counters = { Resolved = 0, Missing = 0, CacheHits = 0 }
	missingPaths, missingSeen = {}, {}
end

return Resolver
