-- Core/VisualSystemContract: shared, pure contracts for independent visual systems.
-- This module deliberately has no Roblox or executor dependencies so contracts can be tested offline.
local Contract = {}

Contract.CapabilityStates = {
	Available = "available",
	Unavailable = "unavailable",
	Failed = "failed",
	NotTested = "not-tested",
}

local function finitePositive(value)
	return type(value) == "number" and value == value and value > 0 and value < math.huge
end

function Contract.ValidateEffect(effect)
	if type(effect) ~= "table" then return false, "effect descriptor must be a table" end
	if type(effect.Name) ~= "string" or effect.Name == "" then return false, "effect Name is required" end
	if type(effect.Step) ~= "function" then return false, "effect Step(dt) is required" end
	if effect.Rate ~= nil and not finitePositive(effect.Rate) then return false, "effect Rate must be a finite positive number" end
	for _, key in ipairs({ "IsVisible", "Refresh", "Degrade" }) do
		if effect[key] ~= nil and type(effect[key]) ~= "function" then
			return false, "effect " .. key .. " must be a function when supplied"
		end
	end
	return true
end

function Contract.NormalizeCapability(value)
	if type(value) == "string" then
		for _, state in pairs(Contract.CapabilityStates) do
			if value == state then return { Status = state } end
		end
		return { Status = "not-tested", Detail = "unrecognized capability state" }
	end
	if type(value) ~= "table" then return { Status = "not-tested" } end
	local status = value.Status
	local valid = false
	for _, state in pairs(Contract.CapabilityStates) do
		if status == state then valid = true; break end
	end
	return {
		Status = valid and status or "not-tested",
		Detail = type(value.Detail) == "string" and value.Detail or nil,
	}
end

-- Candidates are ordered by caller preference. Each candidate has Name and Requires = { capabilityName, ... }.
-- A candidate is selected only when every required capability is explicitly available.
function Contract.SelectBackend(candidates, capabilities)
	if type(candidates) ~= "table" then return nil, "no backend candidates supplied" end
	capabilities = type(capabilities) == "table" and capabilities or {}
	local rejected = {}
	for _, candidate in ipairs(candidates) do
		if type(candidate) == "table" and type(candidate.Name) == "string" then
			local missing
			for _, requirement in ipairs(candidate.Requires or {}) do
				local result = Contract.NormalizeCapability(capabilities[requirement])
				if result.Status ~= "available" then
					missing = requirement .. " (" .. result.Status .. ")"
					break
				end
			end
			if not missing then return candidate.Name, nil end
			rejected[#rejected + 1] = candidate.Name .. ": " .. missing
		end
	end
	return nil, #rejected > 0 and table.concat(rejected, "; ") or "no valid backend candidates"
end

function Contract.NotificationKey(feature, operation, capability, status)
	local function part(value) return tostring(value or "unknown"):lower():gsub("[^%w%-_]+", "-") end
	return table.concat({ part(feature), part(operation), part(capability), part(status) }, "|")
end

function Contract.ClampDelta(dt, maximum)
	maximum = finitePositive(maximum) and maximum or 0.25
	if type(dt) ~= "number" or dt ~= dt or dt < 0 then return 0 end
	return math.min(dt, maximum)
end

return Contract
