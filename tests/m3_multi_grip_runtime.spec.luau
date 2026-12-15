-- M3 Multi-Tool Grip runtime specification. Run in Roblox Studio/Luau.
local MultiGrip = require(script.Parent.Parent.Core.MultiToolGripTemplates)
local Grip = require(script.Parent.Parent.Core.GripController)
local passed = 0
local function expect(condition, label) assert(condition, label); passed += 1 end
local function fakeTool(name, grip)
    local tool = { Name = name, Parent = {}, Grip = grip or CFrame.new() }
    function tool:IsA(className) return className == "Tool" end
    return tool
end

local builtins = MultiGrip.GetBuiltins(Grip)
expect(builtins["Head Tower"] and #builtins["Head Tower"] == 4, "Head Tower ordered built-in exists")
expect(builtins["Long Stick"] and #builtins["Long Stick"] == 5, "Long Stick ordered built-in exists")
expect(builtins["Floating Aura"] and #builtins["Floating Aura"] == 8, "Floating Aura ordered built-in exists")
expect(MultiGrip.GetBuiltin("Unknown", Grip) == nil, "unknown built-in rejected")
expect(MultiGrip.ValidateName("bad/name") == false, "unsafe template name rejected")
expect(MultiGrip.ValidateName("My Arrangement") == false, "spaces rejected so settings sanitizer retains the template key")

local a, b, c = fakeTool("Duplicate"), fakeTool("Duplicate"), fakeTool("Third")
local entries = {
    { Id = "session-a", Name = a.Name, Tool = a },
    { Id = "session-b", Name = b.Name, Tool = b },
    { Id = "session-c", Name = c.Name, Tool = c },
}
local sessionToken = "session-A"
local recorder = assert(MultiGrip.NewRecorder("Recorded", sessionToken))
expect(MultiGrip.RecordStep(recorder, entries[1], Grip.Capture(a), Grip) == true, "first actual instance recorded")
expect(MultiGrip.RecordStep(recorder, entries[1], Grip.Capture(a), Grip) == false, "same instance cannot be recorded twice")
expect(MultiGrip.RecordStep(recorder, entries[2], Grip.GetBuiltin("Forward"), Grip) == true, "duplicate-name second instance recorded independently")
local template = assert(MultiGrip.FinishRecording(recorder, Grip))
expect(#template.Steps == 2, "recording preserves ordered steps")
expect(template.Steps[1].SourceToolId == "session-a" and template.Steps[2].SourceToolId == "session-b", "recording stores actual session instance IDs")
expect(template.SessionToken == sessionToken, "recording stores the registry session token")

local registry = { SessionToken = sessionToken, GetToolById = function(_, id) if id == "session-b" then return b elseif id == "session-a" then return a end end }
local resolved, missing = MultiGrip.Resolve(template, entries, registry)
expect(#resolved == 2 and missing == 0, "same-session IDs resolve exact instances")
expect(resolved[1].Entry.Tool == a and resolved[2].Entry.Tool == b, "duplicate names do not affect identity mapping")

local beforeA, beforeB = a.Grip, b.Grip
local ok, _, stats = MultiGrip.Apply(template, entries, registry, Grip)
expect(ok == true and stats.Applied == 2, "ordered template applies to both actual instances")
expect(a.Grip ~= beforeA and b.Grip ~= beforeB, "each instance receives its own step configuration")
expect(Grip.RestoreOriginal(a) == true and Grip.RestoreOriginal(b) == true, "each instance restores its own original Grip")

local registryNewSession = { SessionToken = "session-B", GetToolById = function() return nil end }
local remapped, remapMissing = MultiGrip.Resolve(template, { entries[3], entries[2] }, registryNewSession)
expect(#remapped == 2 and remapMissing == 0, "unmatched old session IDs map by explicit selected order")
expect(remapped[1].Entry.Tool == c and remapped[2].Entry.Tool == b, "cross-session remapping uses instance order, not names")
local serialized = assert(MultiGrip.Serialize(template, Grip))
expect(serialized.step_1 ~= nil and serialized.step_2 ~= nil and serialized.Count == 2, "serialized steps use persistence-safe string keys")
expect(serialized[1] == nil and serialized.SessionToken == sessionToken, "serialization preserves session identity without numeric array keys")
local restored = assert(MultiGrip.Deserialize(serialized, Grip))
expect(#restored.Steps == 2 and restored.SessionToken == sessionToken, "serialized template round-trips with ordered steps")

local bad = { Name = "Bad", Steps = {} }
for i = 1, 21 do bad.Steps[i] = { Config = Grip.GetBuiltin("Classic") } end
expect(MultiGrip.Validate(bad, Grip) == nil, "more than 20 steps rejected")
print(string.format("M3 Multi-Tool Grip runtime tests: %d passed", passed))
return passed
