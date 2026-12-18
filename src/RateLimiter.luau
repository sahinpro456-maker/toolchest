--!strict
--[=[
	RateLimiter: token-bucket rate limiting per key (usually per Player).

	Each key owns a bucket that holds up to `capacity` tokens and refills at
	`refillPerSecond`. An action costs tokens; if the bucket is empty the action
	is refused. This allows short bursts but caps the long-term rate, which is
	exactly what you want for RemoteEvents.

	```lua
	local limiter = RateLimiter.new({ capacity = 10, refillPerSecond = 2 })

	remote.OnServerEvent:Connect(function(player, ...)
		if not limiter:Consume(player) then
			return -- too many requests, drop it
		end
		-- handle request
	end)

	Players.PlayerRemoving:Connect(function(player)
		limiter:Remove(player) -- IMPORTANT: otherwise the Player is kept in memory
	end)
	```

	Need a plain cooldown (one use every N seconds)? `RateLimiter.cooldown(3)`.
]=]

export type Options = {
	--- Maximum tokens a bucket can hold (= the largest allowed burst).
	capacity: number,
	--- Tokens added per second.
	refillPerSecond: number,
	--- Time source in seconds. Defaults to os.clock. Inject one for tests.
	clock: (() -> number)?,
}

export type RateLimiter = {
	--- Tries to spend `cost` tokens (default 1). Returns true if allowed.
	Consume: (self: RateLimiter, key: unknown, cost: number?) -> boolean,
	--- Tokens currently available for the key (does not spend anything).
	Peek: (self: RateLimiter, key: unknown) -> number,
	--- Seconds until `cost` tokens are available (0 if already available, math.huge if never).
	GetRetryAfter: (self: RateLimiter, key: unknown, cost: number?) -> number,
	--- Refills the key's bucket to full.
	Reset: (self: RateLimiter, key: unknown) -> (),
	--- Forgets the key. Call this when a Player leaves.
	Remove: (self: RateLimiter, key: unknown) -> (),
	--- Forgets every key whose bucket is already full again. Returns how many were removed.
	Sweep: (self: RateLimiter) -> number,
	Clear: (self: RateLimiter) -> (),
	GetTrackedCount: (self: RateLimiter) -> number,
}

type Bucket = {
	tokens: number,
	updated: number,
}

local RateLimiterClass = {}
RateLimiterClass.__index = RateLimiterClass

function RateLimiterClass.new(options: Options): RateLimiter
	assert(type(options) == "table", "RateLimiter.new expects an options table")
	assert(
		type(options.capacity) == "number" and options.capacity > 0 and options.capacity < math.huge,
		"RateLimiter: capacity must be a positive finite number"
	)
	assert(
		type(options.refillPerSecond) == "number"
			and options.refillPerSecond >= 0
			and options.refillPerSecond < math.huge,
		"RateLimiter: refillPerSecond must be a finite number >= 0"
	)

	return setmetatable({
		_capacity = options.capacity,
		_rate = options.refillPerSecond,
		_clock = options.clock or os.clock,
		_buckets = {} :: { [unknown]: Bucket },
		_count = 0,
	}, RateLimiterClass) :: any
end

-- Returns the key's bucket brought up to date. Creates a full bucket on first use.
local function refreshed(self: any, key: unknown): Bucket
	local now: number = self._clock()
	local bucket: Bucket? = self._buckets[key]
	if not bucket then
		local fresh: Bucket = { tokens = self._capacity, updated = now }
		self._buckets[key] = fresh
		self._count += 1
		return fresh
	end

	local elapsed = now - bucket.updated
	if elapsed > 0 then
		bucket.tokens = math.min(self._capacity, bucket.tokens + elapsed * self._rate)
	end
	-- Always follow the clock, even backwards (e.g. a custom clock was adjusted).
	-- Otherwise a clock that jumped back would stop the bucket from refilling.
	bucket.updated = now
	return bucket
end

function RateLimiterClass.Consume(self: any, key: unknown, cost: number?): boolean
	local amount = cost or 1
	assert(type(amount) == "number" and amount >= 0, "RateLimiter: cost must be a number >= 0")

	local bucket = refreshed(self, key)
	if bucket.tokens >= amount then
		bucket.tokens -= amount
		return true
	end
	return false
end

function RateLimiterClass.Peek(self: any, key: unknown): number
	if self._buckets[key] == nil then
		return self._capacity -- unknown keys have a full bucket; don't allocate for a peek
	end
	return refreshed(self, key).tokens
end

function RateLimiterClass.GetRetryAfter(self: any, key: unknown, cost: number?): number
	local amount = cost or 1
	if amount > self._capacity then
		return math.huge
	end
	local missing = amount - RateLimiterClass.Peek(self, key)
	if missing <= 0 then
		return 0
	end
	if self._rate == 0 then
		return math.huge
	end
	return missing / self._rate
end

function RateLimiterClass.Reset(self: any, key: unknown)
	local bucket = refreshed(self, key)
	bucket.tokens = self._capacity
end

function RateLimiterClass.Remove(self: any, key: unknown)
	if self._buckets[key] ~= nil then
		self._buckets[key] = nil
		self._count -= 1
	end
end

function RateLimiterClass.Sweep(self: any): number
	local removed = 0
	local keys = {}
	for key in self._buckets do
		table.insert(keys, key)
	end
	for _, key in keys do
		if refreshed(self, key).tokens >= self._capacity then
			self._buckets[key] = nil
			self._count -= 1
			removed += 1
		end
	end
	return removed
end

function RateLimiterClass.Clear(self: any)
	self._buckets = {}
	self._count = 0
end

function RateLimiterClass.GetTrackedCount(self: any): number
	return self._count
end

--- A cooldown: each key may act once every `seconds`.
local function cooldown(seconds: number, clock: (() -> number)?): RateLimiter
	assert(type(seconds) == "number" and seconds > 0, "RateLimiter.cooldown: seconds must be > 0")
	return RateLimiterClass.new({
		capacity = 1,
		refillPerSecond = 1 / seconds,
		clock = clock,
	})
end

return {
	new = RateLimiterClass.new,
	cooldown = cooldown,
}
