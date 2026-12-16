--!nocheck
-- Randomised and model-based tests. Every run uses fixed seeds, so failures are reproducible.
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Signal = require("../src/Signal")
local Validate = require("../src/Validate")
local RateLimiter = require("../src/RateLimiter")
local TableUtil = require("../src/TableUtil")
local Format = require("../src/Format")
local WeightedRandom = require("../src/WeightedRandom")
local StateMachine = require("../src/StateMachine")
local V = Validate

local function intBetween(rng, low, high)
	return low + math.floor(rng() * (high - low + 1))
end

-- A random value of (almost) any shape an exploiter could send through a remote.
local function garbage(rng, depth)
	local kind = intBetween(rng, 1, depth > 3 and 9 or 11)
	if kind == 1 then
		return nil
	elseif kind == 2 then
		return rng() < 0.5
	elseif kind == 3 then
		return (rng() - 0.5) * 10 ^ intBetween(rng, 0, 20)
	elseif kind == 4 then
		return intBetween(rng, -5, 200)
	elseif kind == 5 then
		return ({ 0 / 0, math.huge, -math.huge, -0.0 })[intBetween(rng, 1, 4)]
	elseif kind == 6 then
		local bytes = {}
		for i = 1, intBetween(rng, 0, 40) do
			bytes[i] = string.char(intBetween(rng, 0, 255))
		end
		return table.concat(bytes)
	elseif kind == 7 then
		return function() end
	elseif kind == 8 then
		return coroutine.create(function() end)
	elseif kind == 9 then
		return buffer.create(4)
	elseif kind == 10 then
		local list = {}
		for i = 1, intBetween(rng, 0, 6) do
			list[i] = garbage(rng, depth + 1)
		end
		return list
	end
	local dict = {}
	for _ = 1, intBetween(rng, 0, 6) do
		local key = if rng() < 0.5 then "k" .. intBetween(rng, 1, 5) else intBetween(rng, -2, 9)
		dict[key] = garbage(rng, depth + 1)
	end
	return dict
end

local schema = V.object({
	itemId = V.string(1, 20),
	quantity = V.integer(1, 99),
	tags = V.optional(V.array(V.string(0, 10), 5)),
	options = V.optional(V.map(V.string(1, 8), V.oneOf(V.boolean(), V.number()), 4)),
	mode = V.literal("buy", "sell"),
})

describe("Fuzz: Validate", function()
	it("never throws on arbitrary input and always explains failures", function()
		local rng = T.seededRng(424242)
		local accepted = 0
		for _ = 1, 20000 do
			local value = garbage(rng, 0)
			local ok, passed, err = pcall(schema, value)
			expect(ok).toBe(true)
			expect(type(passed)).toBe("boolean")
			if passed then
				accepted += 1
			else
				expect(type(err)).toBe("string")
			end
		end
		expect(accepted).toBe(0) -- random garbage must essentially never satisfy a strict schema
	end)

	it("accepts every payload generated from the schema", function()
		local rng = T.seededRng(9)
		for _ = 1, 3000 do
			local payload = {
				itemId = string.rep("x", intBetween(rng, 1, 20)),
				quantity = intBetween(rng, 1, 99),
				mode = if rng() < 0.5 then "buy" else "sell",
			}
			if rng() < 0.5 then
				payload.tags = {}
				for i = 1, intBetween(rng, 0, 5) do
					payload.tags[i] = string.rep("t", intBetween(rng, 0, 10))
				end
			end
			if rng() < 0.5 then
				payload.options = { a = true, bb = intBetween(rng, 0, 9) }
			end
			local ok, err = schema(payload)
			if not ok then
				error(`valid payload rejected: {err}`)
			end
		end
	end)

	it("rejects a valid payload once any single field is corrupted", function()
		local rng = T.seededRng(31)
		local fields = { "itemId", "quantity", "mode" }
		for _ = 1, 3000 do
			local payload = { itemId = "sword", quantity = 3, mode = "buy" }
			local field = fields[intBetween(rng, 1, #fields)]
			local replacement = garbage(rng, 3)
			if replacement ~= payload[field] then
				payload[field] = replacement
				local ok = schema(payload)
				-- the corrupted value may accidentally still be valid (e.g. quantity 5): re-check by hand
				if ok then
					if field == "itemId" then
						expect(type(replacement) == "string" and utf8.len(replacement) ~= nil).toBe(true)
					elseif field == "quantity" then
						expect(type(replacement) == "number" and replacement % 1 == 0).toBe(true)
					else
						expect(replacement == "buy" or replacement == "sell").toBe(true)
					end
				end
			end
		end
	end)
end)

describe("Fuzz: Signal (model based)", function()
	it("matches a simple reference model under random operations", function()
		for seed = 1, 25 do
			local rng = T.seededRng(seed * 7919)
			local signal = Signal.new()
			local connections = {} -- id -> connection
			local live = {} -- ordered list of ids that should still be connected
			local nextId = 0
			local calls

			for _ = 1, 400 do
				local action = intBetween(rng, 1, 10)
				if action <= 4 then
					nextId += 1
					local id = nextId
					connections[id] = signal:Connect(function()
						table.insert(calls, id)
					end)
					table.insert(live, id)
				elseif action <= 6 and #live > 0 then
					local index = intBetween(rng, 1, #live)
					connections[live[index]]:Disconnect()
					table.remove(live, index)
				elseif action == 7 and #live > 0 then
					-- a connection that disconnects itself on its first call
					nextId += 1
					local id = nextId
					connections[id] = signal:Once(function()
						table.insert(calls, id)
					end)
					table.insert(live, id)
				else
					calls = {}
					local expected = table.clone(live)
					signal:Fire()
					expect(calls).toEqual(expected)
					-- Once connections are gone after firing
					local remaining = {}
					for _, id in live do
						if connections[id].Connected then
							table.insert(remaining, id)
						end
					end
					live = remaining
					expect(signal:GetConnectionCount()).toBe(#live)
				end
			end
		end
	end)
end)

describe("Fuzz: RateLimiter", function()
	it("never allows more than capacity + refill over any run", function()
		for seed = 1, 20 do
			local rng = T.seededRng(seed * 104729)
			local now = 0
			local capacity = intBetween(rng, 1, 10)
			local rate = intBetween(rng, 0, 5) / 2
			local limiter = RateLimiter.new({
				capacity = capacity,
				refillPerSecond = rate,
				clock = function()
					return now
				end,
			})
			local spent = 0
			for _ = 1, 500 do
				now += rng() * 2
				local cost = intBetween(rng, 0, capacity + 1)
				if limiter:Consume("k", cost) then
					spent += cost
				end
				local tokens = limiter:Peek("k")
				expect(tokens >= -1e-9).toBe(true)
				expect(tokens <= capacity + 1e-9).toBe(true)
				expect(spent <= capacity + rate * now + 1e-6).toBe(true)
			end
		end
	end)
end)

describe("Fuzz: TableUtil", function()
	local function tree(rng, depth)
		if depth > 3 or rng() < 0.3 then
			return ({ 1, "s", true, 2.5 })[intBetween(rng, 1, 4)]
		end
		local result = {}
		if rng() < 0.5 then
			for i = 1, intBetween(rng, 0, 4) do
				result[i] = tree(rng, depth + 1)
			end
		else
			for _ = 1, intBetween(rng, 0, 4) do
				result["k" .. intBetween(rng, 1, 6)] = tree(rng, depth + 1)
			end
		end
		return result
	end

	it("deepCopy equals the original and is fully independent", function()
		local rng = T.seededRng(5)
		for _ = 1, 1500 do
			local original = tree(rng, 0)
			local copy = TableUtil.deepCopy(original)
			expect(TableUtil.deepEqual(original, copy)).toBe(true)
			expect(TableUtil.deepEqual(copy, original)).toBe(true)
			if type(original) == "table" then
				expect(copy).toNotBe(original)
			end
		end
	end)

	it("deepMerge(a, {}) equals a, and merging never changes the inputs", function()
		local rng = T.seededRng(6)
		for _ = 1, 1500 do
			local a, b = tree(rng, 0), tree(rng, 0)
			if type(a) == "table" and type(b) == "table" then
				local snapshotA, snapshotB = TableUtil.deepCopy(a), TableUtil.deepCopy(b)
				expect(TableUtil.deepEqual(TableUtil.deepMerge(a, {}), a)).toBe(true)
				TableUtil.deepMerge(a, b)
				expect(TableUtil.deepEqual(a, snapshotA)).toBe(true)
				expect(TableUtil.deepEqual(b, snapshotB)).toBe(true)
			end
		end
	end)

	it("shuffle always returns a permutation", function()
		local rng = T.seededRng(8)
		for _ = 1, 1000 do
			local array = {}
			for i = 1, intBetween(rng, 0, 30) do
				array[i] = intBetween(rng, 1, 10)
			end
			local shuffled = TableUtil.shuffle(array, rng)
			local a, b = table.clone(array), table.clone(shuffled)
			table.sort(a)
			table.sort(b)
			expect(a).toEqual(b)
		end
	end)

	it("chunk then flatten returns the original", function()
		local rng = T.seededRng(11)
		for _ = 1, 500 do
			local array = {}
			for i = 1, intBetween(rng, 0, 40) do
				array[i] = i
			end
			local size = intBetween(rng, 1, 7)
			local flat = {}
			for _, piece in TableUtil.chunk(array, size) do
				expect(#piece >= 1 and #piece <= size).toBe(true)
				for _, v in piece do
					table.insert(flat, v)
				end
			end
			expect(flat).toEqual(array)
		end
	end)
end)

describe("Fuzz: Format", function()
	it("commas round-trips integers", function()
		local rng = T.seededRng(21)
		for _ = 1, 3000 do
			local n = intBetween(rng, -1e9, 1e9) * intBetween(rng, 1, 1e5)
			local text = Format.commas(n)
			local parsed = tonumber((string.gsub(text, ",", "")))
			expect(parsed).toBe(n)
		end
	end)

	it("parseAbbreviated(abbreviate(n)) is close to n", function()
		local rng = T.seededRng(22)
		for _ = 1, 3000 do
			local n = 10 ^ (rng() * 30)
			local parsed = Format.parseAbbreviated(Format.abbreviate(n, 6))
			expect(parsed ~= nil).toBe(true)
			expect(math.abs(parsed - n) / n < 2e-6).toBe(true)
		end
	end)

	it("abbreviate never shows four digits before the suffix", function()
		local rng = T.seededRng(23)
		for _ = 1, 3000 do
			local n = 10 ^ (rng() * 30)
			local text = Format.abbreviate(n)
			local digits = string.match(text, "^(%d+)")
			expect(#digits <= 3).toBe(true)
		end
	end)

	it("duration and clock agree on the total", function()
		local rng = T.seededRng(24)
		for _ = 1, 2000 do
			local total = intBetween(rng, 0, 400 * 86400)
			local days, hours, minutes, seconds = 0, 0, 0, 0
			for amount, unit in string.gmatch(Format.duration(total), "(%d+)(%a)") do
				amount = tonumber(amount)
				if unit == "d" then
					days = amount
				elseif unit == "h" then
					hours = amount
				elseif unit == "m" then
					minutes = amount
				else
					seconds = amount
				end
			end
			expect(days * 86400 + hours * 3600 + minutes * 60 + seconds).toBe(total)
		end
	end)
end)

describe("Fuzz: WeightedRandom and StateMachine", function()
	it("probabilities always sum to 1 and rolls only return known items", function()
		local rng = T.seededRng(31337)
		for _ = 1, 300 do
			local entries = {}
			for i = 1, intBetween(rng, 1, 12) do
				entries[i] = { item = i, weight = if rng() < 0.2 then 0 else rng() * 100 }
			end
			entries[#entries + 1] = { item = "anchor", weight = 1 } -- guarantees a positive total
			local loot = WeightedRandom.new(entries, rng)
			local sum = 0
			for _, entry in entries do
				sum += loot:GetProbability(entry.item) * (if entry.weight > 0 then 1 else 0)
			end
			expect(math.abs(sum - 1) < 1e-9).toBe(true)
			for _ = 1, 50 do
				local item = loot:Roll()
				expect(loot:GetProbability(item) > 0).toBe(true)
			end
		end
	end)

	it("only ever moves along allowed edges", function()
		local rng = T.seededRng(77)
		local names = { "A", "B", "C", "D", "E" }
		local states = {}
		local edges = {}
		for _, from in names do
			local targets = {}
			edges[from] = {}
			for _, to in names do
				if rng() < 0.4 then
					table.insert(targets, to)
					edges[from][to] = true
				end
			end
			states[from] = { transitions = targets }
		end
		local machine = StateMachine.new({ initial = "A", states = states })
		for _ = 1, 2000 do
			local before = machine:GetState()
			local target = names[intBetween(rng, 1, #names)]
			local moved = machine:Transition(target)
			expect(moved).toBe(edges[before][target] == true)
			expect(machine:GetState()).toBe(if moved then target else before)
		end
	end)
end)
