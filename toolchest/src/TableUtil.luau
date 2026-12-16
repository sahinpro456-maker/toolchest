--!strict
--[=[
	TableUtil: the table helpers every project ends up rewriting.

	Nothing here mutates its input unless the name says so (`...InPlace`).
	Functions that need randomness take an injected `rng` (a function returning
	[0, 1), default math.random) so they can be tested deterministically.
]=]

local TableUtil = {}

type Rng = () -> number

-- Checks ------------------------------------------------------------------

--- True for a table whose keys are exactly 1..n (an empty table counts as an array).
function TableUtil.isArray(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local count = 0
	for key in value :: { [unknown]: unknown } do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return false
		end
		count += 1
	end
	return count == #(value :: { unknown })
end

function TableUtil.isEmpty(t: { [any]: any }): boolean
	return next(t) == nil
end

function TableUtil.count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- Copying and comparing -----------------------------------------------------

function TableUtil.shallowCopy<T>(t: T & {}): T
	local copy = {}
	for key, value in t :: any do
		copy[key] = value
	end
	return copy :: any
end

local function deepCopyInner(value: any, seen: { [any]: any }): any
	if type(value) ~= "table" then
		return value
	end
	if seen[value] ~= nil then
		return seen[value]
	end
	local copy = {}
	seen[value] = copy
	for key, inner in value do
		copy[deepCopyInner(key, seen)] = deepCopyInner(inner, seen)
	end
	local metatable = getmetatable(value)
	if type(metatable) == "table" then
		setmetatable(copy, metatable) -- metatables are shared, not copied
	end
	return copy
end

--- Recursive copy. Handles cycles. Functions/userdata are copied by reference and
--- metatables are shared with the original.
function TableUtil.deepCopy<T>(t: T): T
	return deepCopyInner(t, {})
end

local function deepEqualInner(a: any, b: any, seen: { [any]: any }): boolean
	if a == b then
		return true
	end
	if type(a) == "number" and type(b) == "number" then
		return a ~= a and b ~= b -- NaN equals NaN here
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if seen[a] == b then
		return true
	end
	seen[a] = b

	for key, value in a do
		if not deepEqualInner(value, b[key], seen) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

--- Structural equality. Handles cycles; NaN equals NaN.
function TableUtil.deepEqual(a: unknown, b: unknown): boolean
	return deepEqualInner(a, b, {})
end

local function deepFreezeInner(value: any, seen: { [any]: boolean })
	if type(value) ~= "table" or seen[value] then
		return
	end
	seen[value] = true
	for key, inner in value do
		deepFreezeInner(key, seen)
		deepFreezeInner(inner, seen)
	end
	if not table.isfrozen(value) then
		table.freeze(value)
	end
end

--- Freezes the table and every table inside it. Returns the same table.
function TableUtil.deepFreeze<T>(t: T): T
	deepFreezeInner(t, {})
	return t
end

-- Dictionaries ---------------------------------------------------------------

function TableUtil.keys<K, V>(t: { [K]: V }): { K }
	local result: { K } = {}
	for key in t do
		table.insert(result, key)
	end
	return result
end

function TableUtil.values<K, V>(t: { [K]: V }): { V }
	local result: { V } = {}
	for _, value in t do
		table.insert(result, value)
	end
	return result
end

function TableUtil.mapValues<K, V, R>(t: { [K]: V }, fn: (value: V, key: K) -> R): { [K]: R }
	local result: { [K]: R } = {}
	for key, value in t do
		result[key] = fn(value, key)
	end
	return result
end

function TableUtil.filterValues<K, V>(t: { [K]: V }, predicate: (value: V, key: K) -> boolean): { [K]: V }
	local result: { [K]: V } = {}
	for key, value in t do
		if predicate(value, key) then
			result[key] = value
		end
	end
	return result
end

--- New table with the keys of all arguments; later tables win.
function TableUtil.merge(...: { [any]: any }): { [any]: any }
	local result = {}
	for _, source in { ... } do
		for key, value in source do
			result[key] = value
		end
	end
	return result
end

-- A table that deepMerge should merge key by key. Non-empty arrays are replaced as a whole;
-- an empty table counts as a dictionary so `{}` never wipes out settings.
local function isMergeable(value: any): boolean
	return type(value) == "table" and (next(value) == nil or not TableUtil.isArray(value))
end

--- Like merge, but tables inside tables are merged too. Non-empty arrays are replaced,
--- not merged, and an empty table never erases existing values. Inputs are never modified or aliased.
function TableUtil.deepMerge(base: { [any]: any }, override: { [any]: any }): { [any]: any }
	local result = TableUtil.deepCopy(base)
	for key, value in override do
		if isMergeable(value) and isMergeable(result[key]) then
			result[key] = TableUtil.deepMerge(result[key], value)
		else
			result[key] = TableUtil.deepCopy(value)
		end
	end
	return result
end

-- Arrays -----------------------------------------------------------------------

function TableUtil.map<T, R>(array: { T }, fn: (value: T, index: number) -> R): { R }
	local result: { R } = table.create(#array)
	for index, value in array do
		result[index] = fn(value, index)
	end
	return result
end

function TableUtil.filter<T>(array: { T }, predicate: (value: T, index: number) -> boolean): { T }
	local result: { T } = {}
	for index, value in array do
		if predicate(value, index) then
			table.insert(result, value)
		end
	end
	return result
end

function TableUtil.reduce<T, A>(array: { T }, fn: (accumulator: A, value: T, index: number) -> A, initial: A): A
	local accumulator = initial
	for index, value in array do
		accumulator = fn(accumulator, value, index)
	end
	return accumulator
end

function TableUtil.find<T>(array: { T }, predicate: (value: T, index: number) -> boolean): (T?, number?)
	for index, value in array do
		if predicate(value, index) then
			return value, index
		end
	end
	return nil, nil
end

function TableUtil.contains<T>(array: { T }, needle: T): boolean
	return table.find(array, needle) ~= nil
end

--- Removes duplicates, keeping the first occurrence and the original order.
function TableUtil.unique<T>(array: { T }): { T }
	local seen: { [T]: boolean } = {}
	local result: { T } = {}
	for _, value in array do
		if not seen[value] then
			seen[value] = true
			table.insert(result, value)
		end
	end
	return result
end

function TableUtil.reverse<T>(array: { T }): { T }
	local n = #array
	local result: { T } = table.create(n)
	for i = 1, n do
		result[i] = array[n - i + 1]
	end
	return result
end

--- Splits an array into pieces of at most `size` items.
function TableUtil.chunk<T>(array: { T }, size: number): { { T } }
	assert(type(size) == "number" and size >= 1 and size % 1 == 0, "TableUtil.chunk: size must be an integer >= 1")
	local result: { { T } } = {}
	for i = 1, #array, size do
		table.insert(result, table.move(array, i, math.min(i + size - 1, #array), 1, {}))
	end
	return result
end

--- Groups items by the key returned from `keyFn`.
function TableUtil.groupBy<T, K>(array: { T }, keyFn: (value: T) -> K): { [K]: { T } }
	local result: { [K]: { T } } = {}
	for _, value in array do
		local key = keyFn(value)
		local group = result[key]
		if not group then
			group = {}
			result[key] = group
		end
		table.insert(group :: { T }, value)
	end
	return result
end

local function randomIndex(rng: Rng, upTo: number): number
	-- guards against an rng that returns exactly 1
	return math.min(upTo, math.floor(rng() * upTo) + 1)
end

--- Fisher-Yates shuffle, in place. Returns the same array.
function TableUtil.shuffleInPlace<T>(array: { T }, rng: Rng?): { T }
	local random = rng or math.random
	for i = #array, 2, -1 do
		local j = randomIndex(random, i)
		array[i], array[j] = array[j], array[i]
	end
	return array
end

--- A shuffled copy; the input is untouched.
function TableUtil.shuffle<T>(array: { T }, rng: Rng?): { T }
	return TableUtil.shuffleInPlace(table.clone(array), rng)
end

--- A random element, or nil for an empty array.
function TableUtil.sample<T>(array: { T }, rng: Rng?): T?
	local n = #array
	if n == 0 then
		return nil
	end
	return array[randomIndex(rng or math.random, n)]
end

return TableUtil
