--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local RateLimiter = require("../src/RateLimiter")

local function fakeClock()
	local now = 100
	return function()
		return now
	end, function(seconds)
		now += seconds
	end
end

describe("RateLimiter", function()
	it("allows a burst up to capacity, then refuses", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 3, refillPerSecond = 1, clock = clock })
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(false)
	end)

	it("refills over time", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new({ capacity = 3, refillPerSecond = 1, clock = clock })
		for _ = 1, 3 do
			limiter:Consume("a")
		end
		advance(1)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(false)
		advance(0.5)
		expect(limiter:Consume("a")).toBe(false)
		advance(0.5)
		expect(limiter:Consume("a")).toBe(true)
	end)

	it("never refills beyond capacity", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new({ capacity = 2, refillPerSecond = 10, clock = clock })
		advance(1000)
		expect(limiter:Peek("a")).toBe(2)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(false)
	end)

	it("tracks keys independently", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 1, refillPerSecond = 0, clock = clock })
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(false)
		expect(limiter:Consume("b")).toBe(true)
	end)

	it("supports costs, and refuses costs above capacity", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 5, refillPerSecond = 1, clock = clock })
		expect(limiter:Consume("a", 3)).toBe(true)
		expect(limiter:Consume("a", 3)).toBe(false)
		expect(limiter:Consume("a", 2)).toBe(true)
		expect(limiter:Consume("b", 6)).toBe(false)
	end)

	it("a refused request does not spend tokens", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 2, refillPerSecond = 0, clock = clock })
		expect(limiter:Consume("a", 3)).toBe(false)
		expect(limiter:Peek("a")).toBe(2)
	end)

	it("GetRetryAfter reports the wait time", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new({ capacity = 2, refillPerSecond = 0.5, clock = clock })
		expect(limiter:GetRetryAfter("a")).toBe(0)
		limiter:Consume("a", 2)
		expect(limiter:GetRetryAfter("a")).toBeCloseTo(2)
		advance(1)
		expect(limiter:GetRetryAfter("a")).toBeCloseTo(1)
		expect(limiter:GetRetryAfter("a", 3)).toBe(math.huge)

		local frozen = RateLimiter.new({ capacity = 1, refillPerSecond = 0, clock = clock })
		frozen:Consume("a")
		expect(frozen:GetRetryAfter("a")).toBe(math.huge)
	end)

	it("Peek does not allocate a bucket for unknown keys", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 4, refillPerSecond = 1, clock = clock })
		expect(limiter:Peek("ghost")).toBe(4)
		expect(limiter:GetRetryAfter("ghost")).toBe(0)
		expect(limiter:GetTrackedCount()).toBe(0)
	end)

	it("Reset, Remove, Clear and tracking count", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 1, refillPerSecond = 0, clock = clock })
		limiter:Consume("a")
		limiter:Consume("b")
		expect(limiter:GetTrackedCount()).toBe(2)
		limiter:Reset("a")
		expect(limiter:Consume("a")).toBe(true)
		limiter:Remove("a")
		expect(limiter:GetTrackedCount()).toBe(1)
		limiter:Remove("a") -- removing twice is fine
		expect(limiter:GetTrackedCount()).toBe(1)
		limiter:Clear()
		expect(limiter:GetTrackedCount()).toBe(0)
	end)

	it("Sweep removes buckets that are full again", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.new({ capacity = 2, refillPerSecond = 1, clock = clock })
		limiter:Consume("a")
		limiter:Consume("b", 2)
		advance(1)
		expect(limiter:Sweep()).toBe(1) -- "a" is full again, "b" has 1 of 2
		expect(limiter:GetTrackedCount()).toBe(1)
		advance(1)
		expect(limiter:Sweep()).toBe(1)
		expect(limiter:GetTrackedCount()).toBe(0)
	end)

	it("works with tables (Players) as keys", function()
		local clock = fakeClock()
		local limiter = RateLimiter.new({ capacity = 1, refillPerSecond = 0, clock = clock })
		local playerA, playerB = {}, {}
		expect(limiter:Consume(playerA)).toBe(true)
		expect(limiter:Consume(playerA)).toBe(false)
		expect(limiter:Consume(playerB)).toBe(true)
	end)

	it("cooldown allows one use every N seconds", function()
		local clock, advance = fakeClock()
		local limiter = RateLimiter.cooldown(3, clock)
		expect(limiter:Consume("a")).toBe(true)
		expect(limiter:Consume("a")).toBe(false)
		advance(2.9)
		expect(limiter:Consume("a")).toBe(false)
		advance(0.1)
		expect(limiter:Consume("a")).toBe(true)
	end)

	it("validates its options", function()
		expect(function()
			RateLimiter.new({ capacity = 0, refillPerSecond = 1 })
		end).toThrow("capacity")
		expect(function()
			RateLimiter.new({ capacity = 1, refillPerSecond = -1 })
		end).toThrow("refillPerSecond")
		expect(function()
			RateLimiter.new({ capacity = math.huge, refillPerSecond = 1 })
		end).toThrow("capacity")
		expect(function()
			RateLimiter.cooldown(0)
		end).toThrow("seconds")
	end)

	it("keeps refilling after the clock jumps backwards", function()
		local now = 1000
		local limiter = RateLimiter.new({
			capacity = 2,
			refillPerSecond = 1,
			clock = function()
				return now
			end,
		})
		limiter:Consume("a", 2)
		now = 10 -- clock jumped back
		expect(limiter:Consume("a")).toBe(false)
		now = 11 -- one second later, measured from the new time
		expect(limiter:Consume("a")).toBe(true)
	end)
end)
