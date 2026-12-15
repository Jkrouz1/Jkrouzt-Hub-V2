-- Core/UniverseLifecycle: classify universe/place sessions and observe supported teleport events.
-- This service does not execute code in a destination place. The loader must be run there again
-- unless the owning experience supplies its own supported Roblox client bootstrap.
local ctx = ...
local UniverseLifecycle = {}

local SESSION_KEY = "JkrouztV2Session"
local PENDING_KEY = "JkrouztV2PendingTeleport"
local PENDING_TTL = 180
local GAME_SETTING_NAMESPACES = { "babft", "breakin", "breakin2", "brookhaven", "satkia" }

local function readIdentity()
	local identity = {
		GameId = nil,
		PlaceId = nil,
		JobId = nil,
		ObservedAt = os.time(),
	}
	pcall(function() identity.GameId = tonumber(game.GameId) end)
	pcall(function() identity.PlaceId = tonumber(game.PlaceId) end)
	pcall(function() identity.JobId = tostring(game.JobId) end)
	return identity
end

local function validId(value)
	return type(value) == "number" and value > 0
end

function UniverseLifecycle.Classify(previous, current)
	if type(current) ~= "table" or not validId(current.GameId) or not validId(current.PlaceId) then
		return "Unknown"
	end
	if type(previous) ~= "table" or not validId(previous.GameId) or not validId(previous.PlaceId) then
		return "FirstSession"
	end
	if previous.GameId ~= current.GameId then
		return "DifferentUniverse"
	end
	if previous.PlaceId ~= current.PlaceId then
		return "SameUniversePlaceTransition"
	end
	return "SamePlaceReexecution"
end

local function teleportStateName(state)
	local ok, name = pcall(function() return state.Name end)
	if ok and type(name) == "string" then
		return name
	end
	local value = tostring(state)
	return value:match("TeleportState%.(.+)$") or value
end

local function copyIdentity(identity)
	return {
		GameId = identity.GameId,
		PlaceId = identity.PlaceId,
		JobId = identity.JobId,
		ObservedAt = identity.ObservedAt,
	}
end

-- Accept pending teleport metadata only when it belongs to the immediately
-- preceding session. This prevents stale shared-environment data from being
-- attributed to an unrelated place or universe after environment reuse.
function UniverseLifecycle.ValidatePendingTeleport(pending, previous, now)
	if type(pending) ~= "table" or type(previous) ~= "table" then
		return false
	end
	if not validId(previous.GameId) or not validId(previous.PlaceId) then
		return false
	end
	if tonumber(pending.GameId) ~= previous.GameId
		or tonumber(pending.FromPlaceId) ~= previous.PlaceId
		or not validId(tonumber(pending.TargetPlaceId)) then
		return false
	end
	if type(pending.StartedAt) ~= "number" then
		return false
	end
	local age = (now or os.time()) - pending.StartedAt
	return age >= 0 and age <= PENDING_TTL
end

function UniverseLifecycle.Start(root, shared, log)
	local current = readIdentity()
	local previous = shared[SESSION_KEY]
	local previousSource = "shared environment"
	if type(previous) ~= "table" then
		previous = root.State:Get("settings.lifecycle.lastSession")
		previousSource = "saved settings"
	end
	local transition = UniverseLifecycle.Classify(previous, current)
	local pending = shared[PENDING_KEY]
	local pendingIsFresh = UniverseLifecycle.ValidatePendingTeleport(pending, previous, os.time())

	-- Feature enabled flags are session state, not persisted settings (see Core/Persistence).
	-- Keep universal preferences but clear known game-specific settings when crossing universes.
	if transition == "DifferentUniverse" then
		for _, namespace in ipairs(GAME_SETTING_NAMESPACES) do
			root.State:Set("settings." .. namespace, nil)
		end
		log:Info("UniverseLifecycle", "different universe detected; cleared game-specific settings and retained universal preferences")
	end

	local session = {
		Current = copyIdentity(current),
		Previous = type(previous) == "table" and copyIdentity(previous) or nil,
		Transition = transition,
		PendingTeleport = pendingIsFresh and {
			FromGameId = tonumber(pending.GameId),
			FromPlaceId = tonumber(pending.FromPlaceId),
			TargetPlaceId = tonumber(pending.TargetPlaceId),
			TargetMatchesCurrentPlace = tonumber(pending.TargetPlaceId) == current.PlaceId,
			State = pending.State,
			StartedAt = pending.StartedAt,
		} or nil,
		AutomaticContinuation = false,
		RequiresLoaderInDestination = transition == "SameUniversePlaceTransition" or transition == "DifferentUniverse",
	}

	shared[SESSION_KEY] = copyIdentity(current)
	shared[PENDING_KEY] = nil
	-- Persist only session identity metadata as a fallback when executor shared state does not survive.
	root.State:Set("settings.lifecycle.lastSession", { GameId = current.GameId, PlaceId = current.PlaceId, ObservedAt = current.ObservedAt })
	root.Session = session
	root.State:Set("runtime.session", {
		GameId = current.GameId,
		PlaceId = current.PlaceId,
		JobId = current.JobId,
		Transition = transition,
		PendingTargetPlaceId = pendingIsFresh and tonumber(pending.TargetPlaceId) or nil,
		AutomaticContinuation = false,
		RequiresLoaderInDestination = session.RequiresLoaderInDestination,
	})

	log:Info(
		"UniverseLifecycle",
		"session classified: %s (GameId=%s, PlaceId=%s; previous=%s)",
		transition,
		tostring(current.GameId),
		tostring(current.PlaceId),
		previousSource
	)
	if pendingIsFresh and pending.TargetPlaceId then
		log:Info("UniverseLifecycle", "observed prior teleport target PlaceId=%s", tostring(pending.TargetPlaceId))
	end

	local Scope = ctx.Require("Core/Lifecycle").Scope
	local scope = Scope and Scope.new("UniverseLifecycle", log) or nil
	local active = true

	local function publishTeleport(stateName, targetPlaceId, detail)
		if not active then return end
		local normalized = string.lower(tostring(stateName or "unknown"))
		session.TeleportState = normalized
		session.TargetPlaceId = tonumber(targetPlaceId)
		local snapshot = {
			GameId = current.GameId,
			PlaceId = current.PlaceId,
			Transition = transition,
			TeleportState = normalized,
			TargetPlaceId = tonumber(targetPlaceId),
			Detail = detail and tostring(detail) or nil,
			AutomaticContinuation = false,
			RequiresLoaderInDestination = true,
		}
		root.State:Set("runtime.session", snapshot)
		if normalized == "failed" then
			session.PendingTeleport = nil
			shared[PENDING_KEY] = nil
		elseif normalized == "started" or normalized == "waitingforserver" or normalized == "inprogress" then
			session.PendingTeleport = {
				TargetPlaceId = tonumber(targetPlaceId),
				State = normalized,
				StartedAt = os.time(),
			}
			shared[PENDING_KEY] = {
				GameId = current.GameId,
				FromPlaceId = current.PlaceId,
				TargetPlaceId = tonumber(targetPlaceId),
				State = normalized,
				StartedAt = os.time(),
			}
		end
		log:Info("UniverseLifecycle", "teleport state=%s targetPlaceId=%s", normalized, tostring(targetPlaceId))
	end

	local players = root.Services and root.Services.Players
	local player = players and players.LocalPlayer
	if player then
		local okSignal, signal = pcall(function() return player.OnTeleport end)
		if okSignal and signal then
			local okConnect, connection = pcall(function()
				return signal:Connect(function(state, placeId, spawnName)
					publishTeleport(teleportStateName(state), placeId, spawnName)
				end)
			end)
			if okConnect and connection and scope then
				scope:OnCleanup(function() connection:Disconnect() end)
			end
		end

		local teleportService = root.Services and root.Services.TeleportService
		local okFailure, failureSignal = pcall(function() return teleportService and teleportService.TeleportInitFailed end)
		if okFailure and failureSignal then
			local okConnect, connection = pcall(function()
				return failureSignal:Connect(function(failedPlayer, result, errorMessage, placeId)
					if failedPlayer == player then
						publishTeleport("Failed", placeId, tostring(result) .. ": " .. tostring(errorMessage))
					end
				end)
			end)
			if okConnect and connection and scope then
				scope:OnCleanup(function() connection:Disconnect() end)
			end
		end
	end

	return {
		Snapshot = function()
			return session
		end,
		Destroy = function()
			if not active then return end
			active = false
			if scope then scope:Destroy() end
		end,
	}
end

return UniverseLifecycle
