--!strict
--[=[
	Validate: tiny schema validation, built for RemoteEvent / RemoteFunction input.

	Luau types only exist at compile time. A client can send ANYTHING through a
	remote, so every server handler must check what it receives. Validate makes
	that a one-liner and gives readable error messages.

	```lua
	local V = require(path.to.Validate)

	local buyRequest = V.object({
		itemId = V.string(1, 40),
		quantity = V.integer(1, 99),
		note = V.optional(V.string(0, 100)),
	})

	remote.OnServerEvent:Connect(function(player, payload)
		local ok, err = buyRequest(payload)
		if not ok then
			warn(player.Name, err) -- e.g. "payload.quantity: expected integer, got string"
			return
		end
		-- payload is safe to use here
	end)
	```

	Every checker is a function `(value, path?) -> (ok, errorMessage?)`.
	Numbers reject NaN and infinity. Strings must be valid UTF-8. Arrays must be
	dense. Objects reject unknown keys unless you ask otherwise.

	Secure defaults: strings, arrays and maps are limited to 1000 characters /
	items unless you pass a different limit (use `math.huge` to disable it), so a
	forgotten limit can never let an exploiter send megabytes through a remote.
]=]

export type Checker = (value: unknown, path: string?) -> (boolean, string?)

local Validate = {}

local DEFAULT_LIMIT = 1000

local function fail(path: string?, message: string): (boolean, string?)
	return false, `{path or "value"}: {message}`
end

local function child(path: string?, key: string): string
	return `{path or "value"}.{key}`
end

--- Accepts everything. Useful as a placeholder inside objects.
function Validate.any(): Checker
	return function(_value, _path)
		return true, nil
	end
end

function Validate.boolean(): Checker
	return function(value, path)
		if type(value) ~= "boolean" then
			return fail(path, `expected boolean, got {typeof(value)}`)
		end
		return true, nil
	end
end

local function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

local function checkRange(path: string?, n: number, min: number?, max: number?): (boolean, string?)
	if min ~= nil and n < min then
		return fail(path, `must be >= {min}, got {n}`)
	end
	if max ~= nil and n > max then
		return fail(path, `must be <= {max}, got {n}`)
	end
	return true, nil
end

--- A finite number (NaN and +-infinity are rejected) in an optional range.
function Validate.number(min: number?, max: number?): Checker
	return function(value, path)
		if type(value) ~= "number" then
			return fail(path, `expected number, got {typeof(value)}`)
		end
		if not isFinite(value) then
			return fail(path, "expected a finite number")
		end
		return checkRange(path, value, min, max)
	end
end

--- A whole number in an optional range.
function Validate.integer(min: number?, max: number?): Checker
	return function(value, path)
		if type(value) ~= "number" then
			return fail(path, `expected integer, got {typeof(value)}`)
		end
		if not isFinite(value) or value % 1 ~= 0 then
			return fail(path, "expected an integer")
		end
		return checkRange(path, value, min, max)
	end
end

--- A valid UTF-8 string whose length in CHARACTERS is within the range (max defaults to 1000).
function Validate.string(minLength: number?, maxLength: number?): Checker
	local limit = maxLength or DEFAULT_LIMIT
	return function(value, path)
		if type(value) ~= "string" then
			return fail(path, `expected string, got {typeof(value)}`)
		end
		-- A UTF-8 character is at most 4 bytes: reject huge strings before scanning them.
		if #value > limit * 4 then
			return fail(path, `string too long (max {limit} characters)`)
		end
		local length = utf8.len(value)
		if length == nil then
			return fail(path, "string is not valid UTF-8")
		end
		if minLength ~= nil and length < minLength then
			return fail(path, `string too short (min {minLength} characters)`)
		end
		if length > limit then
			return fail(path, `string too long (max {limit} characters)`)
		end
		return true, nil
	end
end

--- Accepts only the given exact values, e.g. V.literal("sword", "bow").
function Validate.literal(...: any): Checker
	local allowed = { ... }
	local names = {}
	for _, v in allowed do
		table.insert(names, if type(v) == "string" then `"{v}"` else tostring(v))
	end
	local description = table.concat(names, ", ")

	return function(value, path)
		for _, v in allowed do
			if value == v then
				return true, nil
			end
		end
		return fail(path, `expected one of: {description}`)
	end
end

--- Accepts the value if ANY of the checkers accepts it.
function Validate.oneOf(...: Checker): Checker
	local checkers = { ... }
	return function(value, path)
		for _, checker in checkers do
			if checker(value, path) then
				return true, nil
			end
		end
		return fail(path, `did not match any allowed type (got {typeof(value)})`)
	end
end

--- Allows nil, otherwise defers to `checker`.
function Validate.optional(checker: Checker): Checker
	return function(value, path)
		if value == nil then
			return true, nil
		end
		return checker(value, path)
	end
end

--- A dense array (no holes, no string keys) whose items all pass `item` (max length defaults to 1000).
function Validate.array(item: Checker, maxLength: number?): Checker
	local limit = maxLength or DEFAULT_LIMIT
	return function(value, path)
		if type(value) ~= "table" then
			return fail(path, `expected array, got {typeof(value)}`)
		end
		local tbl = value :: { [unknown]: unknown }

		local count = 0
		for key in tbl do
			if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
				return fail(path, "expected an array (found a non-index key)")
			end
			count += 1
			if count > limit then
				return fail(path, `array too long (max {limit} items)`)
			end
		end
		if count ~= #tbl then
			return fail(path, "array has holes")
		end

		for i = 1, count do
			local ok, err = item(tbl[i], `{path or "value"}[{i}]`)
			if not ok then
				return false, err
			end
		end
		return true, nil
	end
end

--- A table with exactly the keys in `shape` (unknown keys are rejected unless
--- `allowExtraKeys` is true). Wrap a field in V.optional to allow it to be missing.
function Validate.object(shape: { [string]: Checker }, allowExtraKeys: boolean?): Checker
	-- Fields are checked in alphabetical order so error messages are deterministic.
	local fieldNames: { string } = {}
	for key in shape do
		table.insert(fieldNames, key)
	end
	table.sort(fieldNames)

	return function(value, path)
		if type(value) ~= "table" then
			return fail(path, `expected table, got {typeof(value)}`)
		end
		local tbl = value :: { [unknown]: unknown }

		for _, key in fieldNames do
			local checker = shape[key]
			local ok, err = checker(tbl[key], child(path, key))
			if not ok then
				return false, err
			end
		end

		if not allowExtraKeys then
			for key in tbl do
				if type(key) ~= "string" or shape[key] == nil then
					return fail(path, `unexpected key '{tostring(key)}'`)
				end
			end
		end
		return true, nil
	end
end

--- A dictionary where every key and value pass their checkers (max size defaults to 1000).
function Validate.map(keyChecker: Checker, valueChecker: Checker, maxSize: number?): Checker
	local limit = maxSize or DEFAULT_LIMIT
	return function(value, path)
		if type(value) ~= "table" then
			return fail(path, `expected table, got {typeof(value)}`)
		end
		local count = 0
		for key, val in value :: { [unknown]: unknown } do
			count += 1
			if count > limit then
				return fail(path, `too many entries (max {limit})`)
			end
			local keyPath = `{path or "value"}[{tostring(key)}]`
			local okKey, errKey = keyChecker(key, keyPath .. "(key)")
			if not okKey then
				return false, errKey
			end
			local okValue, errValue = valueChecker(val, keyPath)
			if not okValue then
				return false, errValue
			end
		end
		return true, nil
	end
end

--- A Vector3 with finite components (NaN / infinity are rejected), optionally limited in length.
--- NaN positions sent through remotes are a classic way to break physics and teleport checks.
function Validate.vector3(maxMagnitude: number?): Checker
	return function(value, path)
		if typeof(value) ~= "Vector3" then
			return fail(path, `expected Vector3, got {typeof(value)}`)
		end
		local vector = value :: Vector3
		if not (isFinite(vector.X) and isFinite(vector.Y) and isFinite(vector.Z)) then
			return fail(path, "Vector3 has a NaN or infinite component")
		end
		if maxMagnitude ~= nil and vector.Magnitude > maxMagnitude then
			return fail(path, `Vector3 is too large (max length {maxMagnitude})`)
		end
		return true, nil
	end
end

--- A CFrame whose 12 components are all finite, optionally with a limited distance from the origin.
function Validate.cframe(maxPositionMagnitude: number?): Checker
	return function(value, path)
		if typeof(value) ~= "CFrame" then
			return fail(path, `expected CFrame, got {typeof(value)}`)
		end
		local cframe = value :: CFrame
		for _, component in { cframe:GetComponents() } do
			if not isFinite(component) then
				return fail(path, "CFrame has a NaN or infinite component")
			end
		end
		if maxPositionMagnitude ~= nil and cframe.Position.Magnitude > maxPositionMagnitude then
			return fail(path, `CFrame is too far from the origin (max {maxPositionMagnitude})`)
		end
		return true, nil
	end
end

--- Checks `typeof(value)`, e.g. V.typeOf("Vector3"), V.typeOf("CFrame").
function Validate.typeOf(typeName: string): Checker
	return function(value, path)
		if typeof(value) ~= typeName then
			return fail(path, `expected {typeName}, got {typeof(value)}`)
		end
		return true, nil
	end
end

--- An Instance, optionally of a specific class (uses :IsA).
function Validate.instance(className: string?): Checker
	return function(value, path)
		if typeof(value) ~= "Instance" then
			return fail(path, `expected Instance, got {typeof(value)}`)
		end
		if className ~= nil and not (value :: Instance):IsA(className) then
			return fail(path, `expected {className}`)
		end
		return true, nil
	end
end

--- Your own rule: `predicate(value)` returns true when the value is acceptable.
function Validate.custom(predicate: (value: unknown) -> boolean, description: string): Checker
	return function(value, path)
		if not predicate(value) then
			return fail(path, description)
		end
		return true, nil
	end
end

--- Runs a checker. Same as calling it directly; reads nicely at call sites.
function Validate.check(checker: Checker, value: unknown): (boolean, string?)
	return checker(value, nil)
end

--- Runs a checker and raises an error when the value is invalid.
function Validate.assert(checker: Checker, value: unknown, label: string?)
	local ok, err = checker(value, label)
	if not ok then
		error(err, 2)
	end
end

return Validate
