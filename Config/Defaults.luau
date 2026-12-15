-- Config/Defaults: default runtime configuration. Overridden by Options.Config passed to the Loader.
return {
	Version = "2.24.5",
	ReExecute = "replace",
	LogLevel = "Info",
	Intro = {
		Enabled = true,
		FrameDirectory = "Jkrouzt/Assets/IntroFrames",
		FrameRate = 12,
	},
	UI = {
		Enabled = true,
		GuiName = "JkrouztV2",
		Style = "Mobile",
		ToggleKey = "RightShift",
		StartVisible = true,
	},
	Games = {
		Enabled = true,
	},
	Plugins = {
		Folder = "Jkrouzt/Plugins",
	},
	Admin = {
		Enabled = true,
		Prefix = ";",
		HistoryLimit = 50,
		ChatInput = true,
	},
	Persistence = {
		Enabled = true,
		Folder = "Jkrouzt",
		File = "settings.json",
	},
}
