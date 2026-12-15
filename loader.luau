-- Jkrouzt Hub V2 loader: the modular workspace is the default runtime.
-- Default launch: loadstring(readfile("Jkrouzt/loader.luau"))()
-- Optional: pass { BasePath = "..." }, { BaseUrl = "..." }, or build-injected Modules.
-- Jkrouzt.bundle.luau is generated compatibility output, not the source of truth.
-- ASSUMPTIONS (executor-dependent, probed with pcall, never assumed): loadstring, readfile/isfile, game:HttpGet.
local options = ... or {}
options.Config = options.Config or {}

-- With the standard workspace layout, no options should be necessary.
-- Bundle mode injects Modules; hosted mode supplies BaseUrl; only source mode defaults to BasePath.
if not options.Modules and not options.BaseUrl and not options.BasePath then
	options.BasePath = "Jkrouzt"
end

local cache, loading = {}, {}
local ctx = { Options = options }

local function nativeFn(name)
	local ok, value = pcall(function()
		return getfenv(1)[name]
	end)
	return ok and type(value) == "function" and value or nil
end

local function fetchSource(path)
	local bundled = options.Modules and options.Modules[path]
	if bundled then
		return bundled
	end
	if options.BasePath then
		local readfile, isfile = nativeFn("readfile"), nativeFn("isfile")
		local file = options.BasePath .. "/" .. path .. ".luau"
		if readfile and isfile and isfile(file) then
			return readfile(file)
		end
	end
	if options.BaseUrl then
		local ok, body = pcall(function()
			return game:HttpGet(options.BaseUrl .. "/" .. path .. ".luau")
		end)
		if ok and type(body) == "string" and #body > 0 then
			return body
		end
		return nil, "HTTP fetch failed for " .. path
	end
	return nil, "no source for module '" .. path .. "'"
end

function ctx.Require(path)
	if cache[path] ~= nil then
		return cache[path]
	end
	if loading[path] then
		error("circular dependency while loading '" .. path .. "'", 2)
	end
	loading[path] = true
	local source, err = fetchSource(path)
	if not source then
		loading[path] = nil
		error(err or ("module not found: " .. path), 2)
	end
	local chunk = source
	if type(source) == "string" then
		local compile = nativeFn("loadstring")
		if not compile then
			loading[path] = nil
			error("loadstring unavailable; source-module mode requires loadstring; use the generated bundle as a compatibility fallback", 2)
		end
		local compiled, compileErr = compile(source, "=Jkrouzt/" .. path)
		if not compiled then
			loading[path] = nil
			error("compile error in " .. path .. ": " .. tostring(compileErr), 2)
		end
		chunk = compiled
	end
	local ok, result = pcall(chunk, ctx)
	loading[path] = nil
	if not ok then
		error("error loading " .. path .. ": " .. tostring(result), 0)
	end
	cache[path] = result == nil and true or result
	return cache[path]
end

function ctx.TryRequire(path)
	return pcall(ctx.Require, path)
end

-- First-to-execute intro: create the overlay before Bootstrap/UI work starts. The player is
-- non-blocking; its RenderStepped animation continues while modules are loaded below.
ctx.IntroFinished = true
ctx.IntroEndReason = "disabled"
if not (options.Config.Intro and options.Config.Intro.Enabled == false) and not (options.Config.UI and options.Config.UI.Enabled == false) then
    ctx.IntroFinished = false
    local eventOk, event = pcall(function() return Instance.new("BindableEvent") end)
    if eventOk then ctx.IntroEndedEvent = event end
    ctx.IntroConfig = {
        -- Follow BasePath / Config.Intro.FrameDirectory so a relocated workspace still finds its local frames.
        dir = (options.Config.Intro and options.Config.Intro.FrameDirectory) or ((options.BasePath or "Jkrouzt") .. "/Assets/IntroFrames"),
        onStart = function(controller)
            ctx.IntroController = controller
            -- Explicit Skip Intro button, attached from outside the protected intro player.
            local okSkip, IntroSkip = ctx.TryRequire("Core/IntroSkip")
            if okSkip and type(IntroSkip) == "table" then pcall(IntroSkip.Attach, controller) end
        end,
        onEnded = function(reason)
            ctx.IntroFinished, ctx.IntroEndReason = true, tostring(reason or "ended")
            if ctx.IntroEndedEvent then pcall(function() ctx.IntroEndedEvent:Fire(ctx.IntroEndReason) end) end
        end,
    }
    local introOk, introController = pcall(ctx.Require, "Core/IntroPlayer")
    if introOk then
        ctx.IntroController = introController
    else
        ctx.IntroFinished, ctx.IntroEndReason = true, "load_error"
        if ctx.IntroEndedEvent then pcall(function() ctx.IntroEndedEvent:Fire("load_error") end) end
        warn("[Jkrouzt][Loader] intro player unavailable; continuing: " .. tostring(introController))
    end
end

local okBoot, Bootstrap = pcall(ctx.Require, "Core/Bootstrap")
if not okBoot then
	warn("[Jkrouzt][Loader] cannot load Core/Bootstrap: " .. tostring(Bootstrap))
	return nil
end
local okRun, runtime, err = pcall(Bootstrap.Run)
if not okRun then
	warn("[Jkrouzt][Loader] fatal: " .. tostring(runtime))
	return nil
end
if not runtime then
	warn("[Jkrouzt][Loader] boot aborted: " .. tostring(err))
end
return runtime
