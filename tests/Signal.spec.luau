--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Signal = require("../src/Signal")

local function collectErrors()
	local errors = {}
	Signal.setErrorHandler(function(err)
		table.insert(errors, err)
	end)
	return errors
end

describe("Signal", function()
	it("passes arguments to callbacks", function()
		local signal = Signal.new()
		local got
		signal:Connect(function(...)
			got = { ... }
		end)
		signal:Fire("a", 2, true)
		expect(got).toEqual({ "a", 2, true })
	end)

	it("calls callbacks in the order they were connected", function()
		local signal = Signal.new()
		local order = {}
		for i = 1, 5 do
			signal:Connect(function()
				table.insert(order, i)
			end)
		end
		signal:Fire()
		expect(order).toEqual({ 1, 2, 3, 4, 5 })
	end)

	it("stops calling a callback after Disconnect", function()
		local signal = Signal.new()
		local calls = 0
		local connection = signal:Connect(function()
			calls += 1
		end)
		expect(connection.Connected).toBe(true)
		signal:Fire()
		connection:Disconnect()
		expect(connection.Connected).toBe(false)
		signal:Fire()
		expect(calls).toBe(1)
		expect(signal:GetConnectionCount()).toBe(0)
	end)

	it("allows Disconnect to be called twice", function()
		local signal = Signal.new()
		local connection = signal:Connect(function() end)
		connection:Disconnect()
		expect(function()
			connection:Disconnect()
		end).toNotThrow()
		expect(signal:GetConnectionCount()).toBe(0)
	end)

	it("disconnects the middle, first and last connection correctly", function()
		local signal = Signal.new()
		local hits = {}
		local a = signal:Connect(function()
			table.insert(hits, "a")
		end)
		local b = signal:Connect(function()
			table.insert(hits, "b")
		end)
		local c = signal:Connect(function()
			table.insert(hits, "c")
		end)
		b:Disconnect()
		signal:Fire()
		expect(hits).toEqual({ "a", "c" })

		hits = {}
		c:Disconnect()
		signal:Fire()
		expect(hits).toEqual({ "a" })

		-- tail was updated: new connections still work
		signal:Connect(function()
			table.insert(hits, "d")
		end)
		a:Disconnect()
		hits = {}
		signal:Fire()
		expect(hits).toEqual({ "d" })
		expect(signal:GetConnectionCount()).toBe(1)
	end)

	it("Once fires a single time", function()
		local signal = Signal.new()
		local calls = 0
		signal:Once(function(value)
			calls += value
		end)
		signal:Fire(5)
		signal:Fire(5)
		expect(calls).toBe(5)
		expect(signal:GetConnectionCount()).toBe(0)
	end)

	it("Wait yields until the signal fires and returns the arguments", function()
		local signal = Signal.new()
		local result
		task.spawn(function()
			result = { signal:Wait() }
		end)
		expect(result).toBeNil() -- still waiting
		signal:Fire("x", "y")
		expect(result).toEqual({ "x", "y" })
		expect(signal:GetConnectionCount()).toBe(0)
	end)

	it("keeps calling other callbacks when one errors", function()
		local errors = collectErrors()
		local signal = Signal.new()
		local calls = 0
		signal:Connect(function()
			calls += 1
		end)
		signal:Connect(function()
			error("boom")
		end)
		signal:Connect(function()
			calls += 1
		end)
		signal:Fire()
		expect(calls).toBe(2)
		expect(#errors).toBe(1)
		expect(errors[1]).toContain("boom")
		Signal.setErrorHandler(nil)
	end)

	it("keeps working after a callback errored (thread reuse)", function()
		local errors = collectErrors()
		local signal = Signal.new()
		local calls = 0
		local bad = signal:Connect(function()
			error("first time only")
		end)
		signal:Connect(function()
			calls += 1
		end)
		signal:Fire()
		bad:Disconnect()
		signal:Fire()
		signal:Fire()
		expect(calls).toBe(3)
		expect(#errors).toBe(1)
		Signal.setErrorHandler(nil)
	end)

	it("handles a callback that disconnects itself", function()
		local signal = Signal.new()
		local calls = 0
		local connection
		connection = signal:Connect(function()
			calls += 1
			connection:Disconnect()
		end)
		signal:Connect(function()
			calls += 10
		end)
		signal:Fire()
		signal:Fire()
		expect(calls).toBe(21)
	end)

	it("handles a callback that disconnects a later callback", function()
		local signal = Signal.new()
		local later
		local hits = {}
		signal:Connect(function()
			table.insert(hits, "first")
			later:Disconnect()
		end)
		later = signal:Connect(function()
			table.insert(hits, "later")
		end)
		signal:Fire()
		expect(hits).toEqual({ "first" })
	end)

	it("does not run connections that were made during the same Fire", function()
		local signal = Signal.new()
		local newCalls = 0
		local connected = false
		signal:Connect(function()
			if not connected then
				connected = true
				signal:Connect(function()
					newCalls += 1
				end)
			end
		end)
		signal:Fire()
		expect(newCalls).toBe(0)
		signal:Fire()
		expect(newCalls).toBe(1)
	end)

	it("supports firing a signal from inside its own callback", function()
		local signal = Signal.new()
		local depth, maxDepth = 0, 0
		signal:Connect(function(n)
			depth += 1
			maxDepth = math.max(maxDepth, depth)
			if n < 3 then
				signal:Fire(n + 1)
			end
			depth -= 1
		end)
		signal:Fire(1)
		expect(maxDepth).toBe(3)
	end)

	it("is not blocked by a callback that yields", function()
		local signal = Signal.new()
		local other = Signal.new()
		local calls = 0
		signal:Connect(function()
			other:Wait() -- parks this callback's thread
			calls += 100
		end)
		signal:Connect(function()
			calls += 1
		end)
		signal:Fire()
		signal:Fire()
		expect(calls).toBe(2)
		other:Fire()
		expect(calls).toBe(202) -- two parked callbacks resumed, +100 each
	end)

	it("DisconnectAll removes every connection", function()
		local signal = Signal.new()
		local calls = 0
		local connections = {}
		for _ = 1, 3 do
			table.insert(
				connections,
				signal:Connect(function()
					calls += 1
				end)
			)
		end
		signal:DisconnectAll()
		signal:Fire()
		expect(calls).toBe(0)
		expect(signal:GetConnectionCount()).toBe(0)
		expect(connections[2].Connected).toBe(false)
	end)

	it("Destroy disconnects everything and ignores further use", function()
		local signal = Signal.new()
		local calls = 0
		signal:Connect(function()
			calls += 1
		end)
		signal:Destroy()
		signal:Fire()
		local late = signal:Connect(function()
			calls += 1
		end)
		signal:Fire()
		expect(calls).toBe(0)
		expect(late.Connected).toBe(false)
		expect(signal:GetConnectionCount()).toBe(0)
	end)

	it("rejects non-function callbacks", function()
		local signal = Signal.new()
		expect(function()
			signal:Connect("nope")
		end).toThrow("expects a function")
	end)

	it("Signal.is recognises signals", function()
		expect(Signal.is(Signal.new())).toBe(true)
		expect(Signal.is({})).toBe(false)
		expect(Signal.is(nil)).toBe(false)
	end)

	it("handles many connections quickly and correctly", function()
		local signal = Signal.new()
		local sum = 0
		for i = 1, 2000 do
			signal:Connect(function(x)
				sum += x
			end)
		end
		signal:Fire(1)
		expect(sum).toBe(2000)
	end)

	it("disconnects tens of thousands of connections quickly in any order", function()
		local n = 30000
		local start = os.clock()
		for _, newestFirst in { true, false } do
			local signal = Signal.new()
			local connections = {}
			for i = 1, n do
				connections[i] = signal:Connect(function() end)
			end
			if newestFirst then
				for i = n, 1, -1 do
					connections[i]:Disconnect()
				end
			else
				for i = 1, n do
					connections[i]:Disconnect()
				end
			end
			expect(signal:GetConnectionCount()).toBe(0)
		end
		-- Was ~7 seconds with a linear scan; a generous bound keeps this test non-flaky.
		expect(os.clock() - start < 1.5).toBe(true)
	end)

	it("keeps the list consistent when disconnecting in random order", function()
		local rng = T.seededRng(2718)
		local signal = Signal.new()
		local connections, hits = {}, {}
		for i = 1, 200 do
			connections[i] = signal:Connect(function()
				hits[i] = (hits[i] or 0) + 1
			end)
		end
		local order = {}
		for i = 1, 200 do
			order[i] = i
		end
		for i = #order, 2, -1 do
			local j = math.floor(rng() * i) + 1
			order[i], order[j] = order[j], order[i]
		end
		for step, index in order do
			connections[index]:Disconnect()
			hits = {}
			signal:Fire()
			expect(signal:GetConnectionCount()).toBe(200 - step)
			expect(hits[index]).toBeNil()
		end
	end)
end)
