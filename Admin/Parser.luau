-- Admin/Parser: deterministic tokenizer; it never evaluates input as Luau.
local Parser = {}

function Parser.Parse(input, prefix)
	if type(input) ~= "string" then
		return nil, "input must be text"
	end
	prefix = type(prefix) == "string" and prefix or ";"
	if input:match("^%s*$") then
		return nil, "empty command"
	end
	local trimmed = input:match("^%s*(.-)%s*$")
	if prefix ~= "" then
		if trimmed:sub(1, #prefix) ~= prefix then
			return nil, "command must start with '" .. prefix .. "'"
		end
		trimmed = trimmed:sub(#prefix + 1)
	end

	local tokens, buffer = {}, {}
	local quote, escaped = nil, false
	local tokenStarted = false
	for i = 1, #trimmed do
		local char = trimmed:sub(i, i)
		if escaped then
			buffer[#buffer + 1] = char
			escaped = false
			tokenStarted = true
		elseif char == "\\" and quote then
			escaped = true
		elseif quote then
			if char == quote then
				quote = nil
			else
				buffer[#buffer + 1] = char
			end
			tokenStarted = true
		elseif char == '"' or char == "'" then
			quote = char
			tokenStarted = true
		elseif char:match("%s") then
			if tokenStarted then
				tokens[#tokens + 1] = table.concat(buffer)
				buffer, tokenStarted = {}, false
			end
		else
			buffer[#buffer + 1] = char
			tokenStarted = true
		end
	end
	if escaped then buffer[#buffer + 1] = "\\" end
	if quote then return nil, "unterminated quoted argument" end
	if tokenStarted then tokens[#tokens + 1] = table.concat(buffer) end
	if #tokens == 0 or tokens[1] == "" then return nil, "missing command name" end

	local name = string.lower(tokens[1])
	table.remove(tokens, 1)
	return { Name = name, Args = tokens, Raw = input }
end

return Parser
