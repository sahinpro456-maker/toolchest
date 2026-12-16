--!strict
--[=[
	WeightedRandom: loot tables and gacha-style "pity" counters.

	Randomness is injected (`rng` returns a number in [0, 1)), so everything is
	deterministic and testable. In a game pass a seeded `Random`:

	```lua
	local random = Random.new()
	local rng = function() return random:NextNumber() end

	local loot = WeightedRandom.new({
		{ item = "Common", weight = 70 },
		{ item = "Rare", weight = 25 },
		{ item = "Legendary", weight = 5 },
	}, rng)

	print(loot:Roll())              -- "Common" most of the time
	print(loot:GetProbability("Rare")) -- 0.25
	```

	IMPORTANT: roll on the SERVER. Anything rolled on the client can be cheated.
]=]

export type Entry<T> = {
	item: T,
	weight: number,
}

export type WeightedTable<T> = {
	Roll: (self: WeightedTable<T>) -> T,
	RollMany: (self: WeightedTable<T>, count: number) -> { T },
	--- Chance (0..1) that a single roll returns `item`.
	GetProbability: (self: WeightedTable<T>, item: T) -> number,
	GetTotalWeight: (self: WeightedTable<T>) -> number,
}

export type PityConfig = {
	--- Chance of success on a normal roll (0..1).
	baseChance: number,
	--- From this roll number on, the chance grows by `softPityStep` per roll.
	softPityStart: number?,
	softPityStep: number?,
	--- The roll number that is guaranteed to succeed.
	hardPity: number,
}

export type Pity = {
	--- Rolls once. Returns true on success (and resets the counter).
	Roll: (self: Pity) -> boolean,
	--- Chance (0..1) that the NEXT roll succeeds.
	GetChance: (self: Pity) -> number,
	--- Failed rolls since the last success. Save this in your player data.
	GetCount: (self: Pity) -> number,
	SetCount: (self: Pity, count: number) -> (),
	Reset: (self: Pity) -> (),
}

local WeightedRandom = {}

local TableClass = {}
TableClass.__index = TableClass

function WeightedRandom.new<T>(entries: { Entry<T> }, rng: (() -> number)?): WeightedTable<T>
	assert(type(entries) == "table" and #entries > 0, "WeightedRandom: entries must be a non-empty array")

	local items: { T } = {}
	local cumulative: { number } = {}
	local weights: { number } = {}
	local total = 0

	for index, entry in entries do
		local weight = entry.weight
		assert(
			type(weight) == "number" and weight >= 0 and weight < math.huge,
			`WeightedRandom: weight of entry {index} must be a finite number >= 0`
		)
		if weight > 0 then
			total += weight
			table.insert(items, entry.item)
			table.insert(weights, weight)
			table.insert(cumulative, total)
		end
	end
	assert(total > 0, "WeightedRandom: at least one entry needs a weight > 0")

	return setmetatable({
		_items = items,
		_weights = weights,
		_cumulative = cumulative,
		_total = total,
		_rng = rng or math.random,
	}, TableClass) :: any
end

function TableClass.Roll(self: any): any
	local cumulative: { number } = self._cumulative
	local target: number = self._rng() * self._total

	-- Binary search: first index whose cumulative weight is greater than target.
	local low, high = 1, #cumulative
	while low < high do
		local mid = (low + high) // 2
		if cumulative[mid] > target then
			high = mid
		else
			low = mid + 1
		end
	end
	return self._items[low]
end

function TableClass.RollMany(self: any, count: number): { any }
	assert(type(count) == "number" and count >= 0 and count % 1 == 0, "WeightedRandom: count must be an integer >= 0")
	local results = table.create(count)
	for i = 1, count do
		results[i] = self:Roll()
	end
	return results
end

function TableClass.GetProbability(self: any, item: any): number
	local sum = 0
	for index, candidate in self._items do
		if candidate == item then
			sum += self._weights[index]
		end
	end
	return sum / self._total
end

function TableClass.GetTotalWeight(self: any): number
	return self._total
end

local PityClass = {}
PityClass.__index = PityClass

function WeightedRandom.pity(config: PityConfig, rng: (() -> number)?, startCount: number?): Pity
	assert(config.baseChance >= 0 and config.baseChance <= 1, "Pity: baseChance must be between 0 and 1")
	assert(config.hardPity >= 1 and config.hardPity % 1 == 0, "Pity: hardPity must be an integer >= 1")
	if config.softPityStart ~= nil then
		assert(
			config.softPityStart >= 1 and config.softPityStart <= config.hardPity,
			"Pity: softPityStart must be between 1 and hardPity"
		)
		assert((config.softPityStep or 0) >= 0, "Pity: softPityStep must be >= 0")
	end

	return setmetatable({
		_config = config,
		_rng = rng or math.random,
		_count = startCount or 0,
	}, PityClass) :: any
end

function PityClass.GetChance(self: any): number
	local config: PityConfig = self._config
	local rollNumber: number = self._count + 1

	if rollNumber >= config.hardPity then
		return 1
	end
	local softStart = config.softPityStart
	if softStart ~= nil and rollNumber >= softStart then
		return math.min(1, config.baseChance + (rollNumber - softStart + 1) * (config.softPityStep or 0))
	end
	return config.baseChance
end

function PityClass.Roll(self: any): boolean
	local success = self._rng() < self:GetChance()
	if success then
		self._count = 0
	else
		self._count += 1
	end
	return success
end

function PityClass.GetCount(self: any): number
	return self._count
end

function PityClass.SetCount(self: any, count: number)
	assert(type(count) == "number" and count >= 0 and count % 1 == 0, "Pity: count must be an integer >= 0")
	self._count = count
end

function PityClass.Reset(self: any)
	self._count = 0
end

return WeightedRandom
