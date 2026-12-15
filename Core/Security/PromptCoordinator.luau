-- Core/Security/PromptCoordinator: serialises confirmation prompts and guarantees that every caller gets an answer.
--   * One prompt at a time: later Ask calls wait their turn, in order.
--   * Single-shot: the first answer wins; later answers (double clicks, a late timer) are ignored.
--   * Only "continue" and "trust" are approvals. Anything else, including a closed or destroyed prompt, a UI error, or Shutdown,
--     returns nil, which the Gateway treats as Cancel. There is no timeout path that approves.
-- Roblox/UI details are injected: deps.NewWaiter() -> { Wait() -> value, Resolve(value) } and deps.Show(prompt, answer) -> close().
-- Pure logic so the behavior is testable with coroutines instead of a UI.
local Coordinator = {}
Coordinator.__index = Coordinator

local VALID = { ["continue"] = true, trust = true }

function Coordinator.new(deps)
	return setmetatable({ _d = deps, _busy = false, _queue = {}, _current = nil, _down = false }, Coordinator)
end

local function finish(self, current, value)
	if current.Answered then
		return false
	end
	current.Answered = true
	if VALID[value] then
		current.Value = value
	end
	current.Waiter.Resolve(current.Value)
	return true
end

-- Yields the calling thread until the user answers. Returns "continue", "trust" or nil (treat nil as Cancel).
function Coordinator:Ask(prompt)
	if self._down then
		return nil
	end
	if self._busy then
		local ticket = self._d.NewWaiter()
		self._queue[#self._queue + 1] = ticket
		ticket.Wait()
		if self._down then
			return nil
		end
	end
	self._busy = true
	local current = { Waiter = self._d.NewWaiter(), Answered = false, Value = nil }
	self._current = current
	local okShow, closeOrError = pcall(self._d.Show, prompt, function(choice)
		finish(self, current, choice)
	end)
	if not okShow then
		finish(self, current, nil)
	end
	local value = current.Waiter.Wait()
	if okShow and type(closeOrError) == "function" then
		pcall(closeOrError)
	end
	self._current = nil
	self._busy = false
	local nextTicket = table.remove(self._queue, 1)
	if nextTicket then
		nextTicket.Resolve(true)
	end
	return value
end

-- Cancels the open prompt and every waiting one; later Asks return nil immediately.
function Coordinator:Shutdown()
	self._down = true
	if self._current then
		finish(self, self._current, nil)
	end
	local waiting = self._queue
	self._queue = {}
	for _, ticket in ipairs(waiting) do
		ticket.Resolve(true)
	end
end

return Coordinator
