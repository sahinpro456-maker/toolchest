--!nocheck
-- A tiny test framework (describe / it / expect) that runs under Lune.
-- No dependencies, so the whole suite works on any machine with `lune`.

local Framework = {}

local tests = {}
local path = {}

function Framework.describe(name, fn)
	table.insert(path, name)
	fn()
	table.remove(path)
end

function Framework.it(name, fn)
	table.insert(tests, {
		name = table.concat(path, " > ") .. " > " .. name,
		fn = fn,
	})
end

local function deepEqual(a, b, seen)
	if a == b then
		return true
	end
	if type(a) == "number" and type(b) == "number" then
		return a ~= a and b ~= b
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	seen = seen or {}
	if seen[a] == b then
		return true
	end
	seen[a] = b
	for k, v in a do
		if not deepEqual(v, b[k], seen) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function show(value)
	if type(value) == "string" then
		return string.format("%q", value)
	end
	if type(value) == "table" then
		local parts = {}
		local keys = {}
		for k in value do
			table.insert(keys, k)
		end
		table.sort(keys, function(x, y)
			return tostring(x) < tostring(y)
		end)
		for _, k in keys do
			table.insert(parts, tostring(k) .. "=" .. show(value[k]))
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(value)
end

function Framework.expect(actual)
	local e = {}

	function e.toBe(expected)
		if actual ~= expected then
			error(`expected {show(expected)}, got {show(actual)}`, 2)
		end
	end

	function e.toNotBe(expected)
		if actual == expected then
			error(`expected value to differ from {show(expected)}`, 2)
		end
	end

	function e.toEqual(expected)
		if not deepEqual(actual, expected) then
			error(`expected {show(expected)}, got {show(actual)}`, 2)
		end
	end

	function e.toBeNil()
		if actual ~= nil then
			error(`expected nil, got {show(actual)}`, 2)
		end
	end

	function e.toBeTruthy()
		if not actual then
			error(`expected a truthy value, got {show(actual)}`, 2)
		end
	end

	function e.toBeFalsy()
		if actual then
			error(`expected a falsy value, got {show(actual)}`, 2)
		end
	end

	function e.toBeCloseTo(expected, epsilon)
		if type(actual) ~= "number" or math.abs(actual - expected) > (epsilon or 1e-9) then
			error(`expected about {expected}, got {show(actual)}`, 2)
		end
	end

	function e.toContain(needle)
		if type(actual) == "string" then
			if not string.find(actual, needle, 1, true) then
				error(`expected {show(actual)} to contain {show(needle)}`, 2)
			end
		elseif not table.find(actual, needle) then
			error(`expected {show(actual)} to contain {show(needle)}`, 2)
		end
	end

	function e.toThrow(fragment)
		local ok, err = pcall(actual)
		if ok then
			error("expected the function to throw, but it did not", 2)
		end
		if fragment and not string.find(tostring(err), fragment, 1, true) then
			error(`expected error containing {show(fragment)}, got {show(tostring(err))}`, 2)
		end
	end

	function e.toNotThrow()
		local ok, err = pcall(actual)
		if not ok then
			error(`expected no error, but got {show(tostring(err))}`, 2)
		end
	end

	return e
end

--- Deterministic random numbers in [0, 1) (LCG). Same seed, same sequence.
function Framework.seededRng(seed)
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function()
		state = (state * 16807) % 2147483647
		return (state - 1) / 2147483646
	end
end

--- Returns a function that yields the given numbers in order, then repeats the last one.
function Framework.sequenceRng(values)
	local index = 0
	return function()
		index = math.min(index + 1, #values)
		return values[index]
	end
end

function Framework.run()
	local process = require("@lune/process")
	local passed, failed = 0, 0
	local failures = {}

	for _, test in tests do
		local ok, err = pcall(test.fn)
		if ok then
			passed += 1
		else
			failed += 1
			table.insert(failures, { name = test.name, err = tostring(err) })
		end
	end

	for _, failure in failures do
		print(`FAIL  {failure.name}\n      {failure.err}\n`)
	end
	print(`{passed} passed, {failed} failed, {passed + failed} total`)
	if failed > 0 then
		process.exit(1)
	end
end

return Framework
