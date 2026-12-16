--!strict
--[=[
	Janitor: collect things that need cleaning up, clean them all in one call.

	Understands, out of the box:
	- RBXScriptConnection   -> :Disconnect()
	- Instance              -> :Destroy()
	- function              -> called
	- thread                -> task.cancel
	- table                 -> :Destroy(), :destroy(), :Disconnect() or :Cleanup()
	- anything + methodName -> object[methodName](object)

	Tasks are cleaned in REVERSE order (last added, first cleaned), like
	destructors. Every task runs even if some of them error; afterwards a single
	combined error is raised so nothing fails silently.

	```lua
	local janitor = Janitor.new()
	janitor:Add(RunService.Heartbeat:Connect(update))
	local part = janitor:Add(Instance.new("Part"))
	janitor:Add(function() print("bye") end)

	janitor:Destroy() -- disconnects, destroys the part, prints "bye"
	```
]=]

export type Janitor = {
	--- Adds an object and returns it. `key` lets you replace a task later:
	--- adding with an existing key cleans the old task first.
	Add: <T>(self: Janitor, object: T, methodName: string?, key: string?) -> T,
	Get: (self: Janitor, key: string) -> any,
	--- Cleans and forgets one object. Returns false if it was not tracked.
	Remove: (self: Janitor, object: unknown) -> boolean,
	RemoveKey: (self: Janitor, key: string) -> boolean,
	GetCount: (self: Janitor) -> number,
	--- Cleans everything; the janitor can be reused afterwards.
	Cleanup: (self: Janitor) -> (),
	--- Cleans everything and makes later Add calls clean their object immediately.
	Destroy: (self: Janitor) -> (),
	IsDestroyed: (self: Janitor) -> boolean,
	--- Destroys this janitor automatically when `instance` is destroyed.
	LinkToInstance: (self: Janitor, instance: Instance) -> (),
}

type Entry = {
	object: any,
	methodName: string?,
	key: string?,
}

local JanitorClass = {}
JanitorClass.__index = JanitorClass

local TABLE_METHODS = { "Destroy", "destroy", "Disconnect", "disconnect", "Cleanup", "cleanup" }

local function findTableMethod(object: any): string?
	for _, name in TABLE_METHODS do
		if type(object[name]) == "function" then
			return name
		end
	end
	return nil
end

local function assertCleanable(object: any, methodName: string?)
	if methodName ~= nil then
		local ok, method = pcall(function()
			return object[methodName]
		end)
		if not ok or type(method) ~= "function" then
			error(`Janitor: object has no method '{methodName}'`, 3)
		end
		return
	end

	local kind = typeof(object)
	if kind == "function" or kind == "RBXScriptConnection" or kind == "Instance" or kind == "thread" then
		return
	end
	if kind == "table" and findTableMethod(object) ~= nil then
		return
	end
	error(
		`Janitor: don't know how to clean up a {kind}. Pass a methodName, or add a function that does the cleanup.`,
		3
	)
end

local function clean(entry: Entry)
	local object = entry.object
	if entry.methodName ~= nil then
		object[entry.methodName](object)
		return
	end

	local kind = typeof(object)
	if kind == "function" then
		object()
	elseif kind == "RBXScriptConnection" then
		object:Disconnect()
	elseif kind == "Instance" then
		object:Destroy()
	elseif kind == "thread" then
		if coroutine.running() ~= object and coroutine.status(object) ~= "dead" then
			task.cancel(object)
		end
	elseif kind == "table" then
		local name = findTableMethod(object)
		if name then
			object[name](object)
		end
	end
end

function JanitorClass.new(): Janitor
	return setmetatable({
		_entries = {} :: { Entry },
		_keys = {} :: { [string]: Entry },
		_destroyed = false,
	}, JanitorClass) :: any
end

function JanitorClass.Add(self: any, object: any, methodName: string?, key: string?): any
	assertCleanable(object, methodName)

	local entry: Entry = { object = object, methodName = methodName, key = key }

	if self._destroyed then
		clean(entry)
		return object
	end

	if key ~= nil then
		self:RemoveKey(key)
		self._keys[key] = entry
	end
	table.insert(self._entries, entry)
	return object
end

function JanitorClass.Get(self: any, key: string): any
	local entry = self._keys[key]
	return if entry then entry.object else nil
end

local function removeEntry(self: any, index: number)
	local entry: Entry = table.remove(self._entries, index) :: any
	if entry.key ~= nil and self._keys[entry.key] == entry then
		self._keys[entry.key] = nil
	end
	clean(entry)
end

function JanitorClass.Remove(self: any, object: unknown): boolean
	local entries: { Entry } = self._entries
	for index = #entries, 1, -1 do
		if entries[index].object == object then
			removeEntry(self, index)
			return true
		end
	end
	return false
end

function JanitorClass.RemoveKey(self: any, key: string): boolean
	local entry: Entry? = self._keys[key]
	if not entry then
		return false
	end
	local entries: { Entry } = self._entries
	for index = #entries, 1, -1 do
		if entries[index] == entry then
			removeEntry(self, index)
			return true
		end
	end
	return false
end

function JanitorClass.GetCount(self: any): number
	return #self._entries
end

function JanitorClass.Cleanup(self: any)
	local entries: { Entry } = self._entries
	self._entries = {}
	self._keys = {}

	local failures: { string } = {}
	for index = #entries, 1, -1 do
		local ok, err = (pcall :: any)(clean, entries[index])
		if not ok then
			table.insert(failures, tostring(err))
		end
	end

	if #failures > 0 then
		error(`Janitor: {#failures} cleanup task(s) failed:\n{table.concat(failures, "\n")}`, 0)
	end
end

function JanitorClass.Destroy(self: any)
	self._destroyed = true
	self:Cleanup()
end

function JanitorClass.IsDestroyed(self: any): boolean
	return self._destroyed
end

function JanitorClass.LinkToInstance(self: any, instance: Instance)
	self:Add(
		instance.Destroying:Connect(function()
			self:Destroy()
		end),
		"Disconnect",
		"__LinkedInstance"
	)
end

return (JanitorClass :: any) :: {
	new: () -> Janitor,
}
