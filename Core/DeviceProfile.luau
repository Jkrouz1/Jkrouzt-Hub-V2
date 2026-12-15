-- Core/DeviceProfile: decides whether this client is a phone/tablet ("Mobile") or a keyboard-and-mouse computer ("Desktop"),
-- and which interface style that suggests. The result is a RECOMMENDATION only: nothing here ever forces or blocks a style.
--
-- Signals (all read from UserInputService, none guessed from screen size):
--   keyboard AND mouse present  -> Desktop   (touch is ignored: touch laptops and hybrids are still computers)
--   no touchscreen              -> Desktop
--   touchscreen without both    -> Mobile
-- Pure logic, no engine objects are required by Classify, so it can be tested under plain Lua 5.3.
local DeviceProfile = {}

DeviceProfile.Styles = { Mobile = "Mobile", Desktop = "Desktop" }

-- input: { Touch = bool, Keyboard = bool, Mouse = bool }. Unknown or missing values count as false.
-- Returns { Kind = "Mobile" | "Desktop", Recommended = <style name>, Reason = <short text>, Touch, Keyboard, Mouse }.
function DeviceProfile.Classify(input)
	input = type(input) == "table" and input or {}
	local touch, keyboard, mouse = input.Touch == true, input.Keyboard == true, input.Mouse == true
	local kind, reason
	if keyboard and mouse then
		kind, reason = "Desktop", "keyboard and mouse detected"
	elseif not touch then
		kind, reason = "Desktop", "no touchscreen detected"
	else
		kind, reason = "Mobile", "touchscreen without keyboard and mouse"
	end
	return {
		Kind = kind,
		Recommended = DeviceProfile.Styles[kind],
		Reason = reason,
		Touch = touch,
		Keyboard = keyboard,
		Mouse = mouse,
	}
end

-- uis: UserInputService (or nil). Never throws; an unreadable property counts as false.
function DeviceProfile.Detect(uis)
	local function read(name)
		if uis == nil then return false end
		local ok, value = pcall(function() return uis[name] end)
		return ok and value == true
	end
	return DeviceProfile.Classify({
		Touch = read("TouchEnabled"),
		Keyboard = read("KeyboardEnabled"),
		Mouse = read("MouseEnabled"),
	})
end

-- True when the chosen style is a poor fit for this device and the person should be asked before continuing.
-- Only the Desktop style on a Mobile device is flagged: Modern and Classic remain usable with touch.
function DeviceProfile.ShouldWarn(profile, style)
	return type(profile) == "table" and profile.Kind == "Mobile" and style == "Desktop"
end

DeviceProfile.WarnTitle = "Desktop is made for PC"
DeviceProfile.WarnBody = "The Desktop style is a large, window-based layout for a keyboard and mouse. On a touchscreen its tabs and buttons are small and harder to tap. Mobile is built for this device."

return DeviceProfile
