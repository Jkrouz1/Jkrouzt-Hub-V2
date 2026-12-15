-- Admin/Result: shared result contract consumed by every Admin presentation.
local Result = {}

function Result.Success(message, data)
	return { Ok = true, Kind = "Success", Message = tostring(message or "Command completed."), Data = data }
end

function Result.Info(message, data)
	return { Ok = true, Kind = "Info", Message = tostring(message or ""), Data = data }
end

function Result.Error(message, code, data)
	return { Ok = false, Kind = "Error", Code = code or "COMMAND_ERROR", Message = tostring(message or "Command failed."), Data = data }
end

function Result.Is(value)
	return type(value) == "table" and type(value.Ok) == "boolean" and type(value.Message) == "string"
end

-- Presentation-neutral classification so every interface labels a result the same way.
-- Level is "success", "info" or "error"; Glyph is readable without colour.
function Result.Level(value)
	if type(value) ~= "table" or value.Ok ~= true then return "error" end
	return value.Kind == "Success" and "success" or "info"
end

local GLYPHS = { success = "OK", info = "i", error = "ERR" } -- plain text: no font-dependent symbols
local LABELS = { success = "Success", info = "Info", error = "Error" }

function Result.Glyph(value) return GLYPHS[Result.Level(value)] end
function Result.Label(value) return LABELS[Result.Level(value)] end

return Result
