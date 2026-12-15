-- Admin/UI/BrowserSubscriptions: owns reversible theme/registry watches for the floating browser.
local BrowserSubscriptions = {}
function BrowserSubscriptions.new(ownerScope, state, registry, Scope, onTheme, onRegistry)
	local scope = Scope.new("AdminCommandBrowser/Subscriptions")
	ownerScope:OnCleanup(function() scope:Destroy() end)
	local active = false
	local manager = {}
	function manager:Start()
		if active then return false end
		active = true
		scope:Subscribe(state, "runtime.themeRevision", onTheme)
		if registry and type(registry.Subscribe) == "function" then
			scope:OnCleanup(registry:Subscribe(onRegistry))
		end
		return true
	end
	function manager:Stop()
		if not active then return false end
		scope:Cleanup()
		active = false
		return true
	end
	function manager:IsActive() return active end
	return manager
end
return BrowserSubscriptions
