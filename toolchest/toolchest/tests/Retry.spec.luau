--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Retry = require("../src/Retry")

local function recorder()
	local waits = {}
	return function(seconds)
		table.insert(waits, seconds)
	end, waits
end

describe("Retry", function()
	it("returns immediately on success", function()
		local wait, waits = recorder()
		local result = Retry.run(function()
			return "value"
		end, { wait = wait })
		expect(result.ok).toBe(true)
		expect(result.value).toBe("value")
		expect(result.attempts).toBe(1)
		expect(#waits).toBe(0)
	end)

	it("retries until it succeeds", function()
		local wait, waits = recorder()
		local result = Retry.run(function(attempt)
			if attempt < 3 then
				error("not yet")
			end
			return attempt
		end, { wait = wait, jitter = 0 })
		expect(result.ok).toBe(true)
		expect(result.value).toBe(3)
		expect(result.attempts).toBe(3)
		expect(waits).toEqual({ 1, 2 })
	end)

	it("gives up after `attempts` tries and reports the last error", function()
		local wait, waits = recorder()
		local calls = 0
		local result = Retry.run(function()
			calls += 1
			error("always broken")
		end, { attempts = 4, wait = wait, jitter = 0 })
		expect(result.ok).toBe(false)
		expect(result.error).toContain("always broken")
		expect(result.attempts).toBe(4)
		expect(calls).toBe(4)
		expect(waits).toEqual({ 1, 2, 4 }) -- no wait after the final failure
	end)

	it("a single attempt never waits", function()
		local wait, waits = recorder()
		local result = Retry.run(function()
			error("x")
		end, { attempts = 1, wait = wait })
		expect(result.ok).toBe(false)
		expect(#waits).toBe(0)
	end)

	it("stops early when shouldRetry says no", function()
		local wait, waits = recorder()
		local calls = 0
		local result = Retry.run(function()
			calls += 1
			error("403 forbidden")
		end, {
			wait = wait,
			shouldRetry = function(err)
				return not string.find(err, "403", 1, true)
			end,
		})
		expect(result.ok).toBe(false)
		expect(result.attempts).toBe(1)
		expect(calls).toBe(1)
		expect(#waits).toBe(0)
	end)

	it("calls onRetry before each wait", function()
		local wait = recorder()
		local log = {}
		Retry.run(function()
			error("e")
		end, {
			attempts = 3,
			wait = wait,
			jitter = 0,
			onRetry = function(err, attempt, delay)
				table.insert(
					log,
					{ attempt = attempt, delay = delay, hasError = string.find(err, "e", 1, true) ~= nil }
				)
			end,
		})
		expect(log).toEqual({
			{ attempt = 1, delay = 1, hasError = true },
			{ attempt = 2, delay = 2, hasError = true },
		})
	end)

	describe("computeDelay", function()
		it("grows exponentially and respects maxDelay", function()
			local options = { baseDelay = 0.5, factor = 3, maxDelay = 10, jitter = 0 }
			expect(Retry.computeDelay(1, options)).toBeCloseTo(0.5)
			expect(Retry.computeDelay(2, options)).toBeCloseTo(1.5)
			expect(Retry.computeDelay(3, options)).toBeCloseTo(4.5)
			expect(Retry.computeDelay(4, options)).toBe(10)
			expect(Retry.computeDelay(20, options)).toBe(10)
		end)

		it("applies jitter by shortening the delay", function()
			local options = { baseDelay = 4, jitter = 0.5 }
			expect(Retry.computeDelay(1, options, function()
				return 0
			end)).toBe(4)
			expect(Retry.computeDelay(1, options, function()
				return 1
			end)).toBe(2)
			expect(Retry.computeDelay(1, { baseDelay = 4, jitter = 1 }, function()
				return 1
			end)).toBe(0)
		end)

		it("never exceeds maxDelay with jitter", function()
			local rng = T.seededRng(7)
			for attempt = 1, 30 do
				local delay = Retry.computeDelay(attempt, { baseDelay = 1, maxDelay = 8, jitter = 0.25 }, rng)
				expect(delay <= 8).toBe(true)
				expect(delay > 0).toBe(true)
			end
		end)

		it("uses options.rng when no rng argument is given", function()
			local delay = Retry.computeDelay(1, {
				baseDelay = 10,
				jitter = 1,
				rng = function()
					return 0.5
				end,
			})
			expect(delay).toBe(5)
		end)
	end)

	it("validates attempts", function()
		expect(function()
			Retry.run(function() end, { attempts = 0 })
		end).toThrow("attempts")
		expect(function()
			Retry.run(function() end, { attempts = 1.5 })
		end).toThrow("attempts")
	end)

	it("supports falsy return values", function()
		local result = Retry.run(function()
			return false
		end, { wait = recorder() })
		expect(result.ok).toBe(true)
		expect(result.value).toBe(false)
	end)
end)
