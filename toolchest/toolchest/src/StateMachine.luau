--!strict
--[=[
	StateMachine: a small finite state machine with validated transitions.

	```lua
	local machine = StateMachine.new({
		initial = "Idle",
		states = {
			Idle = { transitions = { "Walking", "Jumping" } },
			Walking = {
				transitions = { "Idle", "Jumping" },
				onEnter = function(from, data) print("walking, came from", from) end,
				onExit = function(to, data) print("stopped walking, going to", to) end,
			},
			Jumping = { transitions = { "Idle" } },
			Dead = { transitions = {} },
		},
	})

	machine:Start()                 -- runs Idle's onEnter (optional)
	machine:Transition("Walking")   --> true
	machine:Transition("Dead")      --> false (not allowed from Walking)
	```

	Rules:
	- `transitions` lists the states you may go to. Use "*" to allow any state.
	  A state without `transitions` is a dead end.
	- The configuration is validated when the machine is created (unknown
	  states are an error right away, not a bug found in production).
	- Calling Transition from inside onEnter/onExit/OnChange is an error. Use
	  task.defer if a hook needs to trigger the next transition.
	- If onExit errors, the transition is cancelled. If onEnter or a listener
	  errors, the state HAS changed; the error is raised after everything finished.
]=]

export type StateConfig = {
	--- States reachable from this one, or "*" for any state.
	transitions: ({ string } | "*")?,
	onEnter: ((from: string?, data: unknown) -> ())?,
	onExit: ((to: string, data: unknown) -> ())?,
}

export type Config = {
	initial: string,
	states: { [string]: StateConfig },
}

export type StateMachine = {
	GetState: (self: StateMachine) -> string,
	Is: (self: StateMachine, state: string) -> boolean,
	CanTransition: (self: StateMachine, to: string) -> boolean,
	GetAllowedTransitions: (self: StateMachine) -> { string },
	--- Runs the initial state's onEnter. Calling it again does nothing.
	Start: (self: StateMachine) -> (),
	--- Returns true if the transition happened, false if it is not allowed.
	Transition: (self: StateMachine, to: string, data: unknown?) -> boolean,
	--- Listens for changes. Returns a function that removes the listener.
	OnChange: (self: StateMachine, listener: (from: string, to: string, data: unknown) -> ()) -> () -> (),
}

local StateMachineClass = {}
StateMachineClass.__index = StateMachineClass

function StateMachineClass.new(config: Config): StateMachine
	assert(type(config) == "table", "StateMachine.new expects a config table")
	assert(config.states[config.initial] ~= nil, `StateMachine: initial state '{config.initial}' is not defined`)

	for name, state in config.states do
		local transitions = state.transitions
		if transitions ~= nil and transitions ~= "*" then
			for _, target in transitions :: { string } do
				assert(
					config.states[target] ~= nil,
					`StateMachine: state '{name}' lists unknown transition target '{target}'`
				)
			end
		end
	end

	return setmetatable({
		_config = config,
		_state = config.initial,
		_started = false,
		_busy = false,
		_listeners = {} :: { [number]: (string, string, unknown) -> () },
		_nextListenerId = 0,
	}, StateMachineClass) :: any
end

function StateMachineClass.GetState(self: any): string
	return self._state
end

function StateMachineClass.Is(self: any, state: string): boolean
	return self._state == state
end

function StateMachineClass.CanTransition(self: any, to: string): boolean
	local config: Config = self._config
	if config.states[to] == nil then
		return false
	end
	local transitions = config.states[self._state].transitions
	if transitions == "*" then
		return true
	end
	if transitions == nil then
		return false
	end
	return table.find(transitions :: { string }, to) ~= nil
end

function StateMachineClass.GetAllowedTransitions(self: any): { string }
	local config: Config = self._config
	local transitions = config.states[self._state].transitions
	if transitions == nil then
		return {}
	end
	if transitions == "*" then
		local all = {}
		for name in config.states do
			table.insert(all, name)
		end
		table.sort(all)
		return all
	end
	return table.clone(transitions :: { string })
end

function StateMachineClass.Start(self: any)
	if self._started then
		return
	end
	self._started = true

	local onEnter = self._config.states[self._state].onEnter
	if onEnter then
		self._busy = true
		local ok, err = (pcall :: any)(onEnter, nil, nil)
		self._busy = false
		if not ok then
			error(err, 0)
		end
	end
end

function StateMachineClass.Transition(self: any, to: string, data: unknown?): boolean
	if self._busy then
		error("StateMachine: Transition called from inside a hook or listener; use task.defer", 2)
	end
	if not self:CanTransition(to) then
		return false
	end

	local config: Config = self._config
	local from: string = self._state

	self._busy = true

	local onExit = config.states[from].onExit
	if onExit then
		local ok, err = (pcall :: any)(onExit, to, data)
		if not ok then
			self._busy = false
			error(err, 0) -- transition cancelled, state unchanged
		end
	end

	self._state = to
	self._started = true

	local firstError: any = nil
	local failed = false
	local function run(fn: (...any) -> (), ...: any)
		local ok, err = (pcall :: any)(fn, ...)
		if not ok and not failed then
			failed = true
			firstError = err
		end
	end

	local onEnter = config.states[to].onEnter
	if onEnter then
		run(onEnter, from, data)
	end

	-- iterate a snapshot so listeners can unsubscribe while we notify
	local ids = {}
	for id in self._listeners do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		local listener = self._listeners[id]
		if listener then
			run(listener, from, to, data)
		end
	end

	self._busy = false
	if failed then
		error(firstError, 0)
	end
	return true
end

function StateMachineClass.OnChange(self: any, listener: (string, string, unknown) -> ()): () -> ()
	self._nextListenerId += 1
	local id = self._nextListenerId
	self._listeners[id] = listener
	return function()
		self._listeners[id] = nil
	end
end

return (StateMachineClass :: any) :: {
	new: (config: Config) -> StateMachine,
}
