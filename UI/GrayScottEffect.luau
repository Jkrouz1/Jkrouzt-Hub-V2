-- UI/GrayScottEffect: lifecycle adapter joining the pure simulation and a probed renderer.
local ctx = ...
local GrayScott = ctx.Require("Core/GrayScott")
local Renderer = ctx.Require("UI/GrayScottRenderer")

local Effect = {}

function Effect.Create(imageLabel, options)
    options = options or {}
    local pattern = options.Pattern or "Fluid"
    local sim = GrayScott.new(pattern, options.Width, options.Height)
    local renderer = Renderer.new(imageLabel, {
        Width = sim.Width, Height = sim.Height,
        FallbackWidth = options.FallbackWidth, FallbackHeight = options.FallbackHeight,
    })
    local alive = true
    renderer:Render(sim:GetField(), sim.Width, sim.Height)
    local controller = {
        Name = "Gray-Scott",
        Simulation = sim,
        Renderer = renderer,
        Backend = renderer.Backend,
    }

    function controller.Step(dt)
        if not alive then return false end
        -- The shared manager schedules this effect at a capped rate; advance two stable
        -- simulation iterations per update, matching the supplied mobile test guidance.
        sim:Step(2)
        local ok, reason = renderer:Render(sim:GetField(), sim.Width, sim.Height)
        if not ok then error(reason or "Gray-Scott render failed") end
        return true
    end

    function controller.DisturbFromScale(x, y, radius, strength)
        if not alive then return false end
        local gx = math.floor(math.max(0, math.min(0.9999, x)) * sim.Width) + 1
        local gy = math.floor(math.max(0, math.min(0.9999, y)) * sim.Height) + 1
        return sim:Disturb(gx, gy, radius, strength)
    end

    function controller.SetPattern(name)
        if not alive then return false end
        local replacement = GrayScott.new(name, sim.Width, sim.Height)
        sim:Destroy()
        sim = replacement
        controller.Simulation = sim
        return true
    end

    function controller.IsVisible()
        return alive and imageLabel.Parent ~= nil and imageLabel.Visible
    end

    function controller.Refresh()
        if alive then renderer:Render(sim:GetField(), sim.Width, sim.Height) end
    end

    function controller.Degrade()
        -- Simulation resolution is intentionally not mutated mid-run; governor lowers the effect rate.
        return renderer.Backend
    end

    function controller.Destroy()
        if not alive then return end
        alive = false
        sim:Destroy()
        renderer:Destroy()
    end

    controller.DestroyEffect = controller.Destroy
    return controller
end

return Effect
