-- Features/MM2/Quality: the sole retained legacy MM2 utility is Performance Mode.
-- The expanded MM2 feature suite is composed separately by Games/66654135.
local ctx = ...
local function notify(jk, title, text, level, duration)
    if jk and jk.UI and type(jk.UI.Notify) == "function" then
        pcall(jk.UI.Notify, jk.UI, title, text, level or "Info", duration or 5)
    end
end
return {
    {
        Name = "MM2PerformanceMode",
        Description = "Lowers local rendering cost; every value is restored on disable",
        Category = "MM2",
        Type = "Feature",
        DefaultState = false,
        UI = { Control = "Toggle" },
        Start = function(env)
            local jk, scope = env.Jkrouzt, env.Scope
            local lighting, workspace = jk.Services.Lighting, jk.Services.Workspace
            local originals = setmetatable({}, { __mode = "k" }) -- instance -> { property = value }

            local function remember(inst, prop, value)
                local rec = originals[inst]
                if not rec then rec = {}; originals[inst] = rec end
                if rec[prop] == nil then rec[prop] = inst[prop] end
                inst[prop] = value
            end
            local function lower(inst)
                if inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") then
                    remember(inst, "Enabled", false)
                elseif inst:IsA("BasePart") then
                    remember(inst, "CastShadow", false)
                elseif inst:IsA("PostEffect") or inst:IsA("Atmosphere") then
                    if inst:IsA("PostEffect") then remember(inst, "Enabled", false) end
                end
            end

            scope:OnCleanup(function()
                for inst, rec in pairs(originals) do
                    if inst.Parent then
                        for prop, value in pairs(rec) do pcall(function() inst[prop] = value end) end
                    end
                end
                table.clear(originals)
            end)
            remember(lighting, "GlobalShadows", false)
            for _, inst in ipairs(workspace:GetDescendants()) do lower(inst) end
            for _, inst in ipairs(lighting:GetDescendants()) do lower(inst) end
            scope:Connect(workspace.DescendantAdded, function(inst) task.defer(lower, inst) end)
        end,
    },
}
