-- Features/Universal/Visual: rendering and lighting modules. Everything changed is restored on Stop.
local ctx = ...
local Scope = ctx.Require("Core/Lifecycle").Scope
local ESPController = ctx.Require("Core/ESPController")
local Targets = ctx.Require("Core/EntityTargets")

local MAX_HIGHLIGHTS = 30 -- the engine renders at most 31

-- ESP menu helpers. `jk` is bound in Init (UI callbacks only run for initialized, available modules).
local jk
local function bindVisual(env) jk = env.Jkrouzt end

-- Distinct non-player Models in the world, grouped by name so duplicates show how many instances a pick covers.
local function worldEntityOptions()
	local list = { { Label = "Choose entity...", Value = "" } }
	local Players, Workspace = game:GetService("Players"), game:GetService("Workspace")
	local camera, counts, names = Workspace.CurrentCamera, {}, {}
	for _, inst in ipairs(Workspace:GetDescendants()) do
		if inst:IsA("Model") and not Players:GetPlayerFromCharacter(inst) and not (camera and inst:IsDescendantOf(camera)) then
			if not counts[inst.Name] then counts[inst.Name] = 0; names[#names + 1] = inst.Name end
			counts[inst.Name] = counts[inst.Name] + 1
		end
	end
	table.sort(names)
	for index = 1, math.min(#names, 300) do
		local name = names[index]
		list[#list + 1] = { Label = counts[name] > 1 and (name .. "  (x" .. counts[name] .. ")") or name, Value = "name:" .. name }
	end
	return list
end

local function addEntityTarget(value)
	if not jk or type(value) ~= "string" or value == "" then return end
	local current = jk.State:Get("settings.visual.esp.entityNames")
	local nextText, reason = Targets.Append(type(current) == "string" and current or "", value)
	if nextText then
		jk.State:Set("settings.visual.esp.entityNames", nextText)
		jk.State:Set("settings.visual.esp.entities", true)
	elseif jk.UI then
		jk.UI:Notify("ESP entities", tostring(reason), "Warn", 4)
	end
	jk.State:Set("runtime.visual.espPick", "")
end

local function clearEntityTargets()
	if jk then jk.State:Set("settings.visual.esp.entityNames", "") end
end

return {
	{
		Name = "ESP",
		Description = "Unified overlay for players and entities: names, health, distance, outlines, boxes, skeleton, tracers and off-screen arrows, each independent",
		Category = "Visual", Type = "Feature", DefaultState = false, RequiredCapabilities = { "Rendering" },
		Init = bindVisual,
		UI = {
			Control = "Group", Name = "ESP settings", Gap = 6, Width = 210,
			Controls = {
				-- The feature's own enable switch lives in the menu: it is the registry's state path, so no Admin command is needed.
				{ Caption = "Enable ESP", Control = "Toggle", StatePath = "modules.ESP.enabled", Value = false, Width = 54 },
				{
					Control = "Group", Collapsible = true, Collapsed = false, Key = "esp_visuals", Title = "Visuals", Name = "ESPVisuals", Gap = 5, Width = 196,
					Controls = {
						{ Caption = "Names", Control = "Toggle", StatePath = "settings.visual.esp.names", Value = true, Width = 54 },
						{ Caption = "Health bar and value", Control = "Toggle", StatePath = "settings.visual.esp.health", Value = true, Width = 54 },
						{ Caption = "Distance", Control = "Toggle", StatePath = "settings.visual.esp.distance", Value = false, Width = 54 },
						{ Caption = "Team (players)", Control = "Toggle", StatePath = "settings.visual.esp.team", Value = true, Width = 54 },
						{ Caption = "Highlight outline", Control = "Toggle", StatePath = "settings.visual.esp.highlight", Value = false, Width = 54 },
						{ Caption = "Bounding boxes", Control = "Toggle", StatePath = "settings.visual.esp.boxes", Value = false, Width = 54 },
						{ Caption = "Skeleton", Control = "Toggle", StatePath = "settings.visual.esp.skeleton", Value = false, Width = 54 },
						{ Caption = "Tracers", Control = "Toggle", StatePath = "settings.visual.esp.tracers", Value = false, Width = 54 },
						{ Caption = "Off-screen indicators", Control = "Toggle", StatePath = "settings.visual.esp.offscreen", Value = false, Width = 54 },
					},
				},
				{
					Control = "Group", Collapsible = true, Collapsed = true, Key = "esp_players", Title = "Players", Name = "ESPPlayers", Gap = 5, Width = 196,
					Controls = {
						{ Caption = "Show players", Control = "Toggle", StatePath = "settings.visual.esp.players", Value = true, Width = 54 },
						{ Caption = "Hide teammates", Control = "Toggle", StatePath = "settings.visual.esp.teamFilter", Value = false, Width = 54 },
						{ Caption = "Player color (hex)", Control = "TextInput", StatePath = "settings.visual.esp.color", Value = "#749FFF", MaxLength = 7, Placeholder = "#RRGGBB", Width = 90 },
					},
				},
				{
					Control = "Group", Collapsible = true, Collapsed = true, Key = "esp_entities", Title = "Entities", Name = "ESPEntities", Gap = 5, Width = 196,
					Controls = {
						{ Caption = "Track entities", Control = "Toggle", StatePath = "settings.visual.esp.entities", Value = false, Width = 54 },
						{ Caption = "Entity names to track", Control = "TextInput", Layout = "Stack", StatePath = "settings.visual.esp.entityNames", Value = "", MaxLength = 200, Placeholder = "Zombie, Boss, model:Workspace.Mobs.Boss", Width = 190 },
						{ Caption = "Add from world", Control = "Dropdown", Layout = "Stack", StatePath = "runtime.visual.espPick", Value = "", Options = worldEntityOptions, Searchable = true, MaxPopupHeight = 180, Width = 190, OnChanged = addEntityTarget },
						{ Caption = "Name matching", Control = "Segmented", Layout = "Stack", StatePath = "settings.visual.esp.entityMatch", Value = "Exact", Options = { "Exact", "Contains" }, SegmentWidth = 92, Width = 190 },
						{ Caption = "Follow Hitbox target", Control = "Toggle", StatePath = "settings.visual.esp.entityUseHitbox", Value = false, Width = 54 },
						{ Caption = "Show class name", Control = "Toggle", StatePath = "settings.visual.esp.entityInfo", Value = false, Width = 54 },
						{ Caption = "Entity color (hex)", Control = "TextInput", StatePath = "settings.visual.esp.entityColor", Value = "#FFB454", MaxLength = 7, Placeholder = "#RRGGBB", Width = 90 },
						{ Control = "Button", Label = "CLEAR TARGETS", Variant = "Ghost", Width = 190, OnClick = clearEntityTargets },
					},
				},
				{
					Control = "Group", Collapsible = true, Collapsed = true, Key = "esp_range", Title = "Range and appearance", Name = "ESPRange", Gap = 5, Width = 196,
					Controls = {
						{ Caption = "Maximum range", Control = "Slider", Layout = "Stack", StatePath = "settings.visual.esp.range", Value = 1000, Minimum = 25, Maximum = 3000, Step = 25, Width = 190 },
						{ Caption = "Overlay opacity", Control = "Slider", Layout = "Stack", StatePath = "settings.visual.esp.transparency", Value = 0.35, Minimum = 0, Maximum = 0.9, Step = 0.05, Width = 190 },
					},
				},
			},
		},
		Start = function(env) ESPController.new(env) end,
	},
	{
		Name = "XRay",
		Description = "Toggle local map transparency; restores original values when disabled",
		Category = "Visual",
		Type = "Feature",
		DefaultState = false,
		RequiredCapabilities = { "Rendering" },
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local workspace, players = jk.Services.Workspace, jk.Services.Players
			local touched = setmetatable({}, { __mode = "k" })
			local fade = 0.65
			local function isCharacterPart(part)
				local model = part:FindFirstAncestorOfClass("Model")
				return model ~= nil and players:GetPlayerFromCharacter(model) ~= nil
			end
			local function eligible(part)
				return part:IsA("BasePart") and part.Anchored and part.Transparency < 0.95
					and not isCharacterPart(part)
			end
			local function apply(inst)
				if not inst:IsA("BasePart") then return end
				if not eligible(inst) then
					local original = touched[inst]
					if original ~= nil then pcall(function() inst.LocalTransparencyModifier = original end); touched[inst] = nil end
					return
				end
				if touched[inst] == nil then touched[inst] = inst.LocalTransparencyModifier end
				local original = touched[inst]
				inst.LocalTransparencyModifier = original + (1 - original) * fade
			end
			local function sweep() for _, inst in ipairs(workspace:GetDescendants()) do apply(inst) end end
			scope:OnCleanup(function()
				for part, original in pairs(touched) do if part.Parent then pcall(function() part.LocalTransparencyModifier = original end) end end
				table.clear(touched)
			end)
			sweep()
			scope:Connect(workspace.DescendantAdded, function(inst) task.defer(apply, inst) end)
			env.Log:Info("XRay enabled; %d parts adjusted", (function() local n = 0 for _ in pairs(touched) do n += 1 end return n end)())
		end,
	},
	{
		Name = "Fullbright",
		Description = "Removes darkness and fog",
		Category = "Visual",
		Type = "Feature",
		DefaultState = false,
		UI = { Control = "Toggle" },
		Start = function(env)
			local jk, scope = env.Jkrouzt, env.Scope
			local lighting = jk.Services.Lighting
			local original = {
				Brightness = lighting.Brightness,
				ClockTime = lighting.ClockTime,
				FogEnd = lighting.FogEnd,
				GlobalShadows = lighting.GlobalShadows,
				Ambient = lighting.Ambient,
				OutdoorAmbient = lighting.OutdoorAmbient,
			}
			local target = {
				Brightness = 2,
				ClockTime = 14,
				FogEnd = 100000,
				GlobalShadows = false,
				Ambient = Color3.fromRGB(178, 178, 178),
				OutdoorAmbient = Color3.fromRGB(178, 178, 178),
			}
			local function apply()
				for property, value in pairs(target) do
					if lighting[property] ~= value then
						lighting[property] = value
					end
				end
			end
			scope:OnCleanup(function() -- registered first, runs last: after the listeners below are gone
				for property, value in pairs(original) do
					pcall(function()
						lighting[property] = value
					end)
				end
			end)
			apply()
			for property in pairs(target) do
				scope:Connect(lighting:GetPropertyChangedSignal(property), apply)
			end
		end,
	},
}
