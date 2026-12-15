-- Core/WaveMath: pure geometry behind the Abstract Graphical Waves background. No Roblox APIs (Lua/Luau common subset).
-- Every layer is a sum of two sine components with its own frequency, amplitude, speed and phase, so the ribbons drift against
-- each other instead of marching in lock-step. Parallax makes back layers slower, calmer and fainter than front layers.
-- Node columns sit on the ribbons; Connections links neighbouring layers at those columns for a subtle geometric lattice.
local Waves = {}

Waves.MAX_LAYERS = 6
Waves.SAMPLES = 26 -- points per ribbon (SAMPLES - 1 segments)
Waves.NODES = 7 -- node columns per ribbon
local TAU = math.pi * 2

local function clamp(value, low, high)
	if value < low then return low end
	if value > high then return high end
	return value
end
local function lerp(a, b, t) return a + (b - a) * t end

function Waves.Clamp(settings)
	settings = type(settings) == "table" and settings or {}
	return {
		Count = clamp(math.floor(tonumber(settings.Count) or 3), 1, Waves.MAX_LAYERS),
		Amplitude = clamp(tonumber(settings.Amplitude) or 0.055, 0.01, 0.18),
		Frequency = clamp(tonumber(settings.Frequency) or 2.4, 0.5, 8),
		Speed = clamp(tonumber(settings.Speed) or 0.25, 0, 1.5),
		Opacity = clamp(tonumber(settings.Opacity) or 0.82, 0.05, 1), -- stored as a transparency base, like every background style
		Thickness = clamp(tonumber(settings.Thickness) or 2, 1, 5),
		LayerDepth = clamp(tonumber(settings.LayerDepth) or 0.65, 0.1, 1),
		Connections = clamp(tonumber(settings.Connections) or 0.5, 0, 1),
		Parallax = clamp(tonumber(settings.Parallax) or 0.5, 0, 1),
		Gradient = clamp(tonumber(settings.Gradient) or 0.5, 0, 1),
	}
end

-- Deterministic organic constants per layer index (no randomness: the same settings always draw the same picture).
local function hash(index, salt)
	local value = math.sin(index * 127.1 + salt * 311.7) * 43758.5453
	return value - math.floor(value)
end

-- Layer description for ribbon `index` of `count`. Position 0 = back, 1 = front.
function Waves.Layer(index, count, settings)
	local s = settings
	local position = count > 1 and (index - 1) / (count - 1) or 0.5
	local para = s.Parallax
	return {
		Position = position,
		Baseline = 0.5 + (index - (count + 1) / 2) * 0.135 * s.LayerDepth, -- fraction of canvas height
		Amplitude = s.Amplitude * lerp(1, 0.55 + 0.9 * position, para) * (0.9 + hash(index, 1) * 0.2),
		Frequency = s.Frequency * (0.85 + hash(index, 2) * 0.3),
		Phase = hash(index, 3) * TAU,
		Speed = s.Speed * lerp(1, 0.4 + 1.2 * position, para) * (index % 2 == 0 and -1 or 1) * 0.6 + s.Speed * 0.4,
		Alpha = lerp(1, 0.45 + 0.55 * position, para), -- visibility weight (1 = full)
		Thickness = s.Thickness * lerp(1, 0.65 + 0.7 * position, para),
		Harmonic = 1.6 + hash(index, 4) * 0.9, -- ratio of the second sine component
	}
end

-- Vertical offset in -1..1 (multiply by layer.Amplitude * canvas height) at horizontal fraction u (0..1) and time t.
function Waves.Offset(layer, u, t)
	local main = math.sin(u * TAU * layer.Frequency + layer.Phase + t * layer.Speed)
	local second = math.sin(u * TAU * layer.Frequency * layer.Harmonic - layer.Phase * 1.3 - t * layer.Speed * 0.7)
	return main * 0.68 + second * 0.32
end

-- Edge fade so ribbons dissolve at the sides of the canvas instead of ending abruptly.
function Waves.Envelope(u)
	local edge = math.min(u, 1 - u) / 0.12
	edge = clamp(edge, 0, 1)
	return edge * edge * (3 - 2 * edge)
end

-- 0..1 position along the color ramp for a point at u on a layer (controlled variation, scaled by the Gradient setting).
function Waves.ColorMix(layer, u, gradient)
	return clamp((layer.Position * 0.6 + u * 0.4) * gradient, 0, 1)
end

-- Node column fractions for a layer (slightly different per layer so links look woven, not gridded).
function Waves.NodeU(index, node)
	return clamp((node - 0.5) / Waves.NODES + (hash(index, 5 + node) - 0.5) * 0.05, 0.04, 0.96)
end

-- Link visibility for node `node` between layer `index` and `index + 1`: 0 hides it. Higher Connections reveals more links.
function Waves.LinkStrength(index, node, connections)
	if connections <= 0 then return 0 end
	local gate = hash(index * 13 + node, 9)
	if gate > connections then return 0 end
	return 1 - gate / math.max(connections, 0.001) * 0.5
end

-- Pool sizes for a given configuration (used to prove the instance count is bounded).
function Waves.PoolSize(count)
	local c = clamp(math.floor(count), 1, Waves.MAX_LAYERS)
	return c * (Waves.SAMPLES - 1) + c * Waves.NODES + (c - 1) * Waves.NODES
end

return Waves
