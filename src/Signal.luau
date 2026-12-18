--!strict
--[=[
	Signal: a small, fast, fully typed event implementation.

	- Typed arguments through generic packs: `Signal<string, number>`.
	- Callbacks run in reused threads (no coroutine churn on every Fire).
	- One failing callback never stops the other callbacks.
	- Safe to Connect/Disconnect from inside a callback while firing.
	- Callbacks run in the order they were connected.

	```lua
	local Signal = require(path.to.Signal)

	local scored: Signal.Signal<Player, number> = Signal.new()

	local connection = scored:Connect(function(player, points)
		print(player.Name, points)
	end)

	scored:Fire(somePlayer, 10)
	connection:Disconnect()
	```
]=]

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	--- Calls `callback` every time the signal fires.
	Connect: (self: Signal<T...>, callback: (T...) -> ()) -> Connection,
	--- Calls `callback` the first time the signal fires, then disconnects.
	Once: (self: Signal<T...>, callback: (T...) -> ()) -> Connection,
	--- Yields the current thread until the signal fires and returns its arguments.
	Wait: (self: Signal<T...>) -> T...,
	--- Fires the signal. Callbacks start immediately, in connection order.
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
	GetConnectionCount: (self: Signal<T...>) -> number,
	--- Disconnects everything. A destroyed signal ignores Fire and Connect.
	Destroy: (self: Signal<T...>) -> (),
}

type Node = {
	Connected: boolean,
	Disconnect: (self: Node) -> (),
	_signal: any,
	_callback: (...any) -> (),
	_id: number,
	_next: Node?,
	_prev: Node?,
}

local Connection = {}
Connection.__index = Connection

local SignalClass = {}
SignalClass.__index = SignalClass

-- Thread reuse (same idea as GoodSignal): a finished callback leaves its thread
-- parked here so the next Fire does not have to create a new coroutine.
local freeRunnerThread: thread? = nil

local function defaultErrorHandler(err: string)
	-- Surfaces as a normal script error in Roblox (and reaches ScriptContext.Error).
	task.spawn(error, err, 0)
end

local errorHandler: (err: string) -> () = defaultErrorHandler

local function addTraceback(err: any): string
	return debug.traceback(tostring(err), 2)
end

local function callHandler(callback: (...any) -> (), ...: any)
	local acquired = freeRunnerThread
	freeRunnerThread = nil
	-- cast: the type checker cannot express xpcall with a variadic argument pack
	local ok, err = (xpcall :: any)(callback, addTraceback, ...)
	if not ok then
		errorHandler(err :: any)
	end
	freeRunnerThread = acquired
end

local function runner(...: any)
	callHandler(...)
	while true do
		callHandler(coroutine.yield())
	end
end

function Connection.Disconnect(self: Node)
	if not self.Connected then
		return
	end
	self.Connected = false

	-- Doubly linked list: unlinking is O(1) no matter how many connections exist.
	local signal = self._signal
	local previous, following = self._prev, self._next
	if previous then
		previous._next = following
	else
		signal._head = following
	end
	if following then
		following._prev = previous
	else
		signal._tail = previous
	end
	signal._count -= 1
	-- self._next is left untouched on purpose so a Fire loop that is currently
	-- standing on this node can still walk forward.
end

function SignalClass.new(): any
	return setmetatable({
		_head = nil,
		_tail = nil,
		_count = 0,
		_seq = 0,
		_destroyed = false,
	}, SignalClass)
end

function SignalClass.Connect(self: any, callback: (...any) -> ()): Node
	assert(type(callback) == "function", "Signal:Connect expects a function")

	self._seq += 1
	local node: Node = setmetatable({
		Connected = not self._destroyed,
		_signal = self,
		_callback = callback,
		_id = self._seq,
		_next = nil,
		_prev = nil,
	}, Connection) :: any

	if self._destroyed then
		return node
	end

	if self._tail then
		node._prev = self._tail
		self._tail._next = node
	else
		self._head = node
	end
	self._tail = node
	self._count += 1
	return node
end

function SignalClass.Once(self: any, callback: (...any) -> ()): Node
	assert(type(callback) == "function", "Signal:Once expects a function")

	local connection: Node
	connection = self:Connect(function(...)
		if connection.Connected then
			connection:Disconnect()
			callback(...)
		end
	end)
	return connection
end

function SignalClass.Wait(self: any): ...any
	local thread = coroutine.running()
	local connection: Node
	connection = self:Connect(function(...)
		connection:Disconnect()
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function SignalClass.Fire(self: any, ...: any)
	if self._destroyed then
		return
	end

	-- Connections made while we are firing get a higher id and are skipped, so a
	-- callback that connects to its own signal cannot cause an endless loop.
	local lastId = self._seq
	local node: Node? = self._head
	while node do
		if node.Connected and node._id <= lastId then
			if not freeRunnerThread then
				freeRunnerThread = coroutine.create(runner)
			end
			task.spawn(freeRunnerThread :: thread, node._callback, ...)
		end
		node = node._next
	end
end

function SignalClass.DisconnectAll(self: any)
	local node: Node? = self._head
	self._head = nil
	self._tail = nil
	self._count = 0
	while node do
		node.Connected = false
		node = node._next
	end
end

function SignalClass.GetConnectionCount(self: any): number
	return self._count
end

function SignalClass.Destroy(self: any)
	self:DisconnectAll()
	self._destroyed = true
end

local function is(value: unknown): boolean
	return type(value) == "table" and getmetatable(value :: any) == SignalClass
end

--- Replace how callback errors are reported. Pass nil to restore the default.
--- Handy in tests, or to forward errors to your own logging.
local function setErrorHandler(handler: ((err: string) -> ())?)
	errorHandler = handler or defaultErrorHandler
end

return ({
	new = SignalClass.new,
	is = is,
	setErrorHandler = setErrorHandler,
} :: any) :: {
	new: <T...>() -> Signal<T...>,
	is: (value: unknown) -> boolean,
	setErrorHandler: (handler: ((err: string) -> ())?) -> (),
}
