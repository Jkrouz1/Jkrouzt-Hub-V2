-- Core/WavesMath: pure normalized geometry for the selectable Waves motion styles.
local Math = {}
Math.MODES = { "Helix", "Orbit", "FanFlow", "Drift" }
local TAU = math.pi * 2
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function Math.IsMode(mode)
    return mode == "Helix" or mode == "Orbit" or mode == "FanFlow" or mode == "Drift"
end

function Math.Sample(mode, layer, layers, u, time)
    if not Math.IsMode(mode) then mode = "Helix" end
    local depth = (layer - 1) / math.max(1, layers - 1)
    local phase = layer * 0.82
    local envelope = math.sin(math.pi * u) ^ 0.72
    local x, y
    if mode == "Orbit" then
        local angle = u * TAU + time * (0.72 + depth * 0.28) + phase
        local rx = 0.13 + depth * 0.15
        local ry = 0.11 + depth * 0.095
        x = 0.5 + math.cos(angle) * rx
        y = 0.5 + math.sin(angle) * ry + (depth - 0.5) * 0.035
    elseif mode == "FanFlow" then
        local fan = (u - 0.5) * (0.62 + depth * 0.52)
        local twist = u * TAU * 1.35 - time * (0.7 + depth * 0.35) + phase
        local perspective = 0.78 + depth * 0.34
        x = 0.5 + fan * perspective
        y = 0.5 + math.sin(twist) * (0.055 + depth * 0.045) * envelope
            + math.sin(twist * 0.5 + layer) * 0.025
            + (depth - 0.5) * 0.20 + math.cos(twist) * 0.018
    elseif mode == "Drift" then
        local fan = (u - 0.5) * (0.72 + depth * 0.28)
        local wave = math.sin(u * TAU * (1.15 + depth * 0.45) + time * (0.42 + depth * 0.24) + phase)
        local secondary = math.sin(u * TAU * 2.1 - time * 0.31 + phase * 1.7)
        x = 0.5 + fan
        y = 0.5 + wave * (0.075 + depth * 0.035) * envelope
            + secondary * 0.018 + (depth - 0.5) * 0.16
    else -- Helix: a ribbon that winds around a moving depth axis.
        local fan = (u - 0.5) * (0.66 + depth * 0.42)
        local angle = u * TAU * (1.65 + depth * 0.25) - time * (0.9 + depth * 0.32) + phase
        local radius = (0.035 + depth * 0.025) * envelope
        x = 0.5 + fan + math.cos(angle) * radius
        y = 0.5 + math.sin(angle) * (0.085 + depth * 0.045) * envelope
            + (depth - 0.5) * 0.18
    end
    return clamp(x, -0.1, 1.1), clamp(y, -0.1, 1.1), envelope, depth
end

return Math
