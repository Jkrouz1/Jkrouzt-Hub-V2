-- Core/Runtime: assembles the single public Jkrouzt object (the cross-script boundary).
-- Public surface: Version, Generation, Runtime, State, Services, Capabilities, Modules, UI (set by the Interface module), Log, Config.
local Runtime = {}

function Runtime.new(parts)
	local controller = {
		Status = "Booting", -- Booting | Running | Stopping | Stopped
		StartedAt = os.clock(),
		_shutdownHooks = {},
	}

	local root = {
		Version = parts.Config.Version,
		Generation = parts.Generation,
		Config = parts.Config,
		Log = parts.Log,
		State = parts.State,
		Services = parts.Services,
		Capabilities = parts.Capabilities,
		Modules = parts.Modules,
		Runtime = controller,
		UI = nil,
	}

	function controller:GetStatus()
		return self.Status
	end

	function controller:Uptime()
		return os.clock() - self.StartedAt
	end

	-- Runs after all modules are destroyed, in reverse registration order.
	function controller:OnShutdown(fn)
		self._shutdownHooks[#self._shutdownHooks + 1] = fn
	end

	-- Idempotent: safe to call repeatedly or on a half-booted runtime.
	function controller:Shutdown()
		if self.Status == "Stopping" or self.Status == "Stopped" then
			return
		end
		self.Status = "Stopping"
		local log = parts.Log
		local ok, err = pcall(function()
			parts.Modules:Shutdown()
		end)
		if not ok then
			log:Error("Runtime", "module shutdown error: %s", tostring(err))
		end
		for i = #self._shutdownHooks, 1, -1 do
			local hookOk, hookErr = pcall(self._shutdownHooks[i])
			if not hookOk then
				log:Warn("Runtime", "shutdown hook error: %s", tostring(hookErr))
			end
		end
		self._shutdownHooks = {}
		parts.State:Clear()
		root.UI = nil
		self.Status = "Stopped"
		log:Info("Runtime", "generation %d stopped", parts.Generation)
	end

	return root
end

return Runtime
