-- Run in Roblox Studio/Luau with Core/Navigation and Core/Sections available.
local Navigation = require(script.Parent.Parent.Core.Navigation)

local values = {}
local function split(path)
	local parts = {}
	for part in tostring(path):gmatch("[^%.]+") do parts[#parts + 1] = part end
	return parts
end
local state = {}
function state:Get(path)
	local node = values
	for _, part in ipairs(split(path)) do
		if type(node) ~= "table" then return nil end
		node = node[part]
	end
	return node
end
function state:Set(path, value)
	local parts = split(path)
	local node = values
	for index = 1, #parts - 1 do
		local part = parts[index]
		if type(node[part]) ~= "table" then node[part] = {} end
		node = node[part]
	end
	if #parts > 0 then node[parts[#parts]] = value end
end

local function record(id, name, seq)
	return {
		Id = id,
		Owner = "builtin",
		State = "enabled",
		Seq = seq,
		Def = { Name = name, Description = "test", Kind = "category", Category = name, Styles = { Modern = true, Classic = true, Mobile = true } },
	}
end

local records = {
	record("core.home", "Home", 1),
	record("core.movement", "Movement", 2),
	record("core.console", "Console", 3),
	record("core.system", "System", 4),
	record("core.controls_lab", "Controls Lab", 5),
	record("core.controls", "Controls", 6),
	record("core.settings", "Settings", 7),
}

local passed = 0
local function expect(condition, label)
	assert(condition, label)
	passed += 1
end

local function build()
	return Navigation.Build(records, Navigation.Read(state), "Modern")
end

expect(Navigation.AdvancedMode(state) == false, "advanced mode defaults off")
expect(Navigation.IsAdvancedOnly("core.console"), "Console is advanced-only")
expect(Navigation.IsAdvancedOnly("core.system"), "System is advanced-only")
expect(Navigation.IsAdvancedOnly("core.controls_lab"), "Controls Lab is advanced-only")
expect(Navigation.IsAdvancedOnly("core.controls"), "Controls gallery is advanced-only")
expect(not Navigation.IsAdvancedOnly("core.movement"), "ordinary categories are not advanced-only")

local initial = build()
expect(initial.ById["core.home"].Visible, "Home remains visible")
expect(initial.ById["core.settings"].Visible, "Settings remains visible")
expect(initial.ById["core.movement"].Visible, "ordinary category remains visible")
expect(not initial.ById["core.console"].Visible and initial.ById["core.console"].HiddenBy == "advanced", "Console is gated while advanced mode is off")
expect(not initial.ById["core.system"].Visible and initial.ById["core.system"].HiddenBy == "advanced", "System is gated while advanced mode is off")
expect(not initial.ById["core.controls_lab"].Visible, "Controls Lab is gated while advanced mode is off")
expect(not initial.ById["core.controls"].Visible, "Controls gallery is gated while advanced mode is off")

expect(Navigation.SetAdvancedMode(state, true), "advanced mode can be enabled")
local enabled = build()
expect(enabled.ById["core.console"].Visible == false, "advanced pages remain default-hidden after enabling advanced mode")
expect(enabled.ById["core.console"].HiddenBy == "default", "default-hidden reason is retained in advanced mode")
expect(Navigation.SetVisible(state, "core.console", true), "Console can be explicitly shown")
expect(build().ById["core.console"].Visible, "explicitly shown Console becomes visible")

expect(Navigation.SetAdvancedMode(state, false), "advanced mode can be disabled")
expect(not build().ById["core.console"].Visible, "disabling advanced mode hides Console again")
expect(Navigation.Read(state).Visibility["core.console"] == true, "individual visibility preference is preserved")
expect(Navigation.SetAdvancedMode(state, true), "advanced mode can be re-enabled")
expect(build().ById["core.console"].Visible, "preserved Console preference is restored")

expect(not Navigation.SetAdvancedMode(state, "yes"), "non-boolean advanced mode is rejected")
expect(Navigation.SetVisible(state, "core.home", false) == false, "pinned Home cannot be hidden")
expect(Navigation.SetVisible(state, "core.settings", false) == false, "pinned Settings cannot be hidden")

Navigation.RestoreAll(state)
expect(Navigation.AdvancedMode(state) == false, "restore all returns advanced mode to default-off")
expect(not build().ById["core.console"].Visible, "restore all returns engineering pages to hidden")
expect(build().ById["core.home"].Visible and build().ById["core.settings"].Visible, "restore all preserves pinned recovery pages")

print(string.format("Phase 2.20.7 runtime tests: %d passed", passed))
return passed
