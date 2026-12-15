-- Core/ESPSubject: pure helpers that read what ESP needs from a Model or BasePart without assuming a Humanoid (duck-typed).
local Subject = {}

local ROOT_PREFERENCE = { "HumanoidRootPart", "UpperTorso", "Torso", "LowerTorso", "Head" }

-- Best part to anchor distance/tracer/label on. Works for partial models; returns nil only if the model has no BasePart at all.
function Subject.RootOf(target)
	if not target then return nil end
	if target:IsA("BasePart") then return target end
	for _, name in ipairs(ROOT_PREFERENCE) do
		local part = target:FindFirstChild(name)
		if part and part:IsA("BasePart") then return part end
	end
	local okPrimary, primary = pcall(function() return target.PrimaryPart end)
	if okPrimary and primary and primary:IsA("BasePart") then return primary end
	for _, descendant in ipairs(target:GetDescendants()) do
		if descendant:IsA("BasePart") then return descendant end
	end
	return nil
end

local function attribute(target, name)
	local ok, value = pcall(function() return target:GetAttribute(name) end)
	if ok and type(value) == "number" and value == value then return value end
	return nil
end

local function valueObject(target, name)
	local child = target:FindFirstChild(name)
	if child and (child:IsA("NumberValue") or child:IsA("IntValue")) and type(child.Value) == "number" then return child.Value end
	return nil
end

-- Returns { Value, Max (or nil), Source = "Humanoid"|"Attribute"|"Value" } when a valid health source exists, else nil.
-- Never invents a number: an entity with no readable health simply has no health display.
function Subject.HealthOf(target)
	if not target or target:IsA("BasePart") then
		local value = target and attribute(target, "Health")
		if value then return { Value = value, Max = attribute(target, "MaxHealth"), Source = "Attribute" } end
		return nil
	end
	local humanoid = target:FindFirstChildOfClass("Humanoid")
	if humanoid and type(humanoid.Health) == "number" then
		return { Value = humanoid.Health, Max = math.max(1, humanoid.MaxHealth or 100), Source = "Humanoid" }
	end
	local value = attribute(target, "Health")
	if value then return { Value = value, Max = attribute(target, "MaxHealth"), Source = "Attribute" } end
	value = valueObject(target, "Health")
	if value then return { Value = value, Max = valueObject(target, "MaxHealth"), Source = "Value" } end
	return nil
end

-- A Humanoid at zero health is dead; anything without a health source is treated as alive.
function Subject.IsAlive(health)
	return health == nil or health.Value > 0
end

function Subject.Ratio(health)
	if not health or not health.Max or health.Max <= 0 then return nil end
	return math.min(1, math.max(0, health.Value / health.Max))
end

return Subject
