-- Admin/ChatAdapter: routes local-player chat commands into the shared Admin engine.
-- Prefers TextChatService.SendingMessage; falls back to Player.Chatted on legacy chat.
-- This adapter never parses or executes commands itself and owns all connections through Scope.
local ChatAdapter = {}

local function isCommand(text, prefix)
	if type(text) ~= "string" then return false end
	local trimmed = text:match("^%s*(.-)%s*$") or ""
	return trimmed ~= "" and type(prefix) == "string" and prefix ~= "" and trimmed:sub(1, #prefix) == prefix
end

local function connect(scope, signal, callback)
	if not signal then return false, "signal unavailable" end
	local ok, connection = pcall(function()
		if scope and type(scope.Connect) == "function" then
			return scope:Connect(signal, callback)
		end
		return signal:Connect(callback)
	end)
	if not ok then return false, tostring(connection) end
	return true, connection
end

function ChatAdapter.Attach(env, admin, scope)
	assert(type(admin) == "table" and type(admin.Execute) == "function", "Admin runtime is required")
	local jk = env.Jkrouzt
	local player = jk.Services:GetLocalPlayer(3)
	if not player then return false, "LocalPlayer unavailable" end

	local function onText(text)
		if not isCommand(text, admin.Prefix) then return end
		-- The shared engine owns parsing, validation, execution, history, and results.
		local ok, err = pcall(admin.Execute, admin, text)
		if not ok and jk.Log then
			jk.Log:Warn("Admin.Chat", "command submission failed: %s", tostring(err))
		end
	end

	-- Prefer the modern local-send signal so modern chat does not also attach a legacy listener.
	local okService, textChatService = pcall(function()
		return jk.Services:Get("TextChatService")
	end)
	if okService and textChatService then
		local okSignal, sendingMessage = pcall(function() return textChatService.SendingMessage end)
		if okSignal and sendingMessage then
			local connected, connectionOrError = connect(scope, sendingMessage, function(message)
				local text = message and message.Text
				if type(text) ~= "string" then return end
				local sourceUserId
				pcall(function() sourceUserId = message.TextSource and message.TextSource.UserId end)
				if sourceUserId ~= nil and sourceUserId ~= player.UserId then return end
				onText(text)
			end)
			if connected then return true, "TextChatService.SendingMessage" end
			if jk.Log then jk.Log:Warn("Admin.Chat", "modern chat connection failed: %s", tostring(connectionOrError)) end
		end
	end

	local okChatted, chatted = pcall(function() return player.Chatted end)
	if okChatted and chatted then
		local connected, connectionOrError = connect(scope, chatted, onText)
		if connected then return true, "Player.Chatted" end
		if jk.Log then jk.Log:Warn("Admin.Chat", "legacy chat connection failed: %s", tostring(connectionOrError)) end
	end
	return false, "no supported local chat signal available"
end

return ChatAdapter
