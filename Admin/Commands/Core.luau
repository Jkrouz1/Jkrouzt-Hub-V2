-- Admin/Commands/Core: safe, read-only foundation commands.
local function definitions()
	return {
		{
			Name = "help", Aliases = { "cmds", "commands" }, Category = "Core",
			Description = "List registered commands or inspect one command.",
			Arguments = { { Name = "command", Type = "string", Required = false } },
			Execute = function(context, args)
				local query = args[1]
				if query then
					local command = context.Registry:Get(query)
					if not command then return context.Result.Error("No command named '" .. query .. "'.", "UNKNOWN_COMMAND") end
					local aliases = #command.Aliases > 0 and (" (aliases: " .. table.concat(command.Aliases, ", ") .. ")") or ""
					return context.Result.Info(context.Prefix .. command.Name .. aliases .. " — " .. command.Description)
				end
				local commands = context.Registry:List()
				local lines = { "Available commands (" .. #commands .. "):" }
				for _, command in ipairs(commands) do
					lines[#lines + 1] = context.Prefix .. command.Name .. " — " .. command.Description
				end
				return context.Result.Info(table.concat(lines, "\n"), { Commands = commands })
			end,
		},
		{
			Name = "cmdbar", Category = "Core",
			Description = "Open the full floating Admin command bar.",
			Execute = function(context)
				local admin = context.Runtime and context.Runtime.Admin
				if not admin or type(admin.OpenBar) ~= "function" then
					return context.Result.Error("The floating command bar is unavailable.", "CMDBAR_UNAVAILABLE")
				end
				admin.OpenBar()
				return context.Result.Success("Floating command bar opened.")
			end,
		},
		{
			Name = "cmdbar2", Category = "Core",
			Description = "Open the draggable lite Admin command bar.",
			Execute = function(context)
				local admin = context.Runtime and context.Runtime.Admin
				if not admin or type(admin.OpenBar2) ~= "function" then
					return context.Result.Error("The lite command bar is unavailable.", "CMDBAR2_UNAVAILABLE")
				end
				admin.OpenBar2()
				return context.Result.Success("Lite command bar opened.")
			end,
		},
		{
			Name = "status", Aliases = { "info" }, Category = "Core",
			Description = "Display Admin and Jkrouzt runtime status.",
			Execute = function(context)
				local runtime = context.Runtime
				local message = "Jkrouzt Admin: ready\nRuntime: " .. tostring(runtime and runtime.Runtime and runtime.Runtime.Status or "standalone")
				message ..= "\nRegistered commands: " .. tostring(context.Registry:Count())
				return context.Result.Success(message)
			end,
		},
		{
			Name = "history", Category = "Core",
			Description = "Show the most recent command results.",
			Arguments = { { Name = "count", Type = "number", Required = false, Min = 1, Max = 20 } },
			Execute = function(context, args)
				local history = context.History()
				local count = math.floor(args[1] or 10)
				local lines = { "Recent command results:" }
				for index = math.max(1, #history - count + 1), #history do
					local item = history[index]
					lines[#lines + 1] = tostring(item.Command or "?") .. ": " .. item.Message
				end
				return context.Result.Info(table.concat(lines, "\n"))
			end,
		},
		{
			Name = "clear", Category = "Core",
			Description = "Clear the Admin command-result history.",
			Execute = function(context)
				context.ClearHistory()
				return context.Result.Success("Command history cleared.")
			end,
		},
	}
end

return definitions
