-- Small API v2 reference plugin. Install with: ;plugin install example
return {
	ApiVersion = 2,
	Name = "example",
	Version = "2.0.0",
	Description = "Demonstrates a command, a shared UI section, settings migration, and cleanup.",
	Init = function(api)
		local settings, reason = api.UI.DeclareSettings({
			Version = 2,
			Schema = {
				enabled = { Type = "boolean", Default = false },
				message = { Type = "string", Default = "Hello from Example", MaxLength = 80 },
			},
			Migrate = function(oldVersion, oldData)
				local migrated = {}
				if oldVersion == 1 then
					migrated.message = oldData.greeting or "Hello from Example"
					migrated.enabled = oldData.enabled == true
				end
				return migrated
			end,
		})
		if not settings then error("could not declare settings: " .. tostring(reason), 0) end

		local page, pageReason = api.UI.RegisterSection({
			id = "example.tools",
			name = "Example",
			description = "A small plugin-owned page.",
			styles = { "Modern", "Classic", "Mobile" },
			preset = { name = "Ocean", colors = { Accent = "#69B7D6", AccentStrong = "#398EAF" } },
		})
		if not page then error("could not register section: " .. tostring(pageReason), 0) end
		assert(page:AddHeading({ id = "title", text = "Example plugin" }))
		assert(page:AddToggle({ id = "enabled", label = "Enable greeting", setting = "enabled" }))
		assert(page:AddTextInput({ id = "message", label = "Greeting", setting = "message", maxLength = 80 }))
		assert(page:AddButton({ id = "notify", label = "Show greeting", callback = function()
			api.Notify("Example", settings.Get("message"), "Info")
		end }))

		local ok, commandReason = api.RegisterCommand({
			Name = "example-hello",
			Aliases = { "exhello" },
			Description = "Show the greeting from the example plugin.",
			Execute = function(context)
				return context.Result.Success(settings.Get("message"))
			end,
		})
		if not ok then error("could not register example command: " .. tostring(commandReason), 0) end
		api.OnCleanup(function() api.Log("example plugin cleanup completed") end)
	end,
}
