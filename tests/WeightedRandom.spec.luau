--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local WeightedRandom = require("../src/WeightedRandom")

describe("WeightedRandom", function()
	describe("table", function()
		local entries = {
			{ item = "A", weight = 1 },
			{ item = "B", weight = 2 },
			{ item = "C", weight = 1 },
		}

		it("maps rng values to the right items (boundaries included)", function()
			local function roll(value)
				return WeightedRandom.new(entries, function()
					return value
				end):Roll()
			end
			expect(roll(0)).toBe("A")
			expect(roll(0.24)).toBe("A")
			expect(roll(0.25)).toBe("B")
			expect(roll(0.74)).toBe("B")
			expect(roll(0.75)).toBe("C")
			expect(roll(0.9999999)).toBe("C")
		end)

		it("survives an rng that wrongly returns exactly 1", function()
			local loot = WeightedRandom.new(entries, function()
				return 1
			end)
			expect(loot:Roll()).toBe("C")
		end)

		it("reports probabilities and total weight", function()
			local loot = WeightedRandom.new(entries)
			expect(loot:GetProbability("A")).toBeCloseTo(0.25)
			expect(loot:GetProbability("B")).toBeCloseTo(0.5)
			expect(loot:GetProbability("missing")).toBe(0)
			expect(loot:GetTotalWeight()).toBe(4)
		end)

		it("adds up the probability of duplicate items", function()
			local loot = WeightedRandom.new({
				{ item = "X", weight = 1 },
				{ item = "Y", weight = 2 },
				{ item = "X", weight = 1 },
			})
			expect(loot:GetProbability("X")).toBeCloseTo(0.5)
		end)

		it("never returns zero-weight items", function()
			local loot = WeightedRandom.new({
				{ item = "never", weight = 0 },
				{ item = "always", weight = 5 },
				{ item = "also never", weight = 0 },
			}, T.seededRng(1))
			for _ = 1, 500 do
				expect(loot:Roll()).toBe("always")
			end
			expect(loot:GetProbability("never")).toBe(0)
		end)

		it("follows the configured distribution", function()
			local loot = WeightedRandom.new({
				{ item = "common", weight = 70 },
				{ item = "rare", weight = 25 },
				{ item = "legendary", weight = 5 },
			}, T.seededRng(12345))
			local counts = { common = 0, rare = 0, legendary = 0 }
			local rolls = 100000
			for _, item in loot:RollMany(rolls) do
				counts[item] += 1
			end
			expect(math.abs(counts.common / rolls - 0.70) < 0.01).toBe(true)
			expect(math.abs(counts.rare / rolls - 0.25) < 0.01).toBe(true)
			expect(math.abs(counts.legendary / rolls - 0.05) < 0.01).toBe(true)
		end)

		it("RollMany returns the requested count", function()
			local loot = WeightedRandom.new(entries, T.seededRng(3))
			expect(#loot:RollMany(0)).toBe(0)
			expect(#loot:RollMany(17)).toBe(17)
		end)

		it("is deterministic for the same seed", function()
			local a = WeightedRandom.new(entries, T.seededRng(99)):RollMany(50)
			local b = WeightedRandom.new(entries, T.seededRng(99)):RollMany(50)
			expect(a).toEqual(b)
		end)

		it("works with a single entry", function()
			local loot = WeightedRandom.new({ { item = "only", weight = 0.001 } }, T.seededRng(2))
			expect(loot:Roll()).toBe("only")
		end)

		it("rejects invalid input", function()
			expect(function()
				WeightedRandom.new({})
			end).toThrow("non-empty")
			expect(function()
				WeightedRandom.new({ { item = "a", weight = -1 } })
			end).toThrow("weight")
			expect(function()
				WeightedRandom.new({ { item = "a", weight = 0 / 0 } })
			end).toThrow("weight")
			expect(function()
				WeightedRandom.new({ { item = "a", weight = math.huge } })
			end).toThrow("weight")
			expect(function()
				WeightedRandom.new({ { item = "a", weight = 0 } })
			end).toThrow("weight > 0")
			expect(function()
				WeightedRandom.new(entries):RollMany(-1)
			end).toThrow("count")
		end)
	end)

	describe("pity", function()
		local config = { baseChance = 0.1, softPityStart = 5, softPityStep = 0.1, hardPity = 10 }

		it("computes the chance of the next roll", function()
			local pity = WeightedRandom.pity(config)
			expect(pity:GetChance()).toBeCloseTo(0.1)
			pity:SetCount(3) -- next is roll 4
			expect(pity:GetChance()).toBeCloseTo(0.1)
			pity:SetCount(4) -- roll 5: soft pity begins
			expect(pity:GetChance()).toBeCloseTo(0.2)
			pity:SetCount(8) -- roll 9
			expect(pity:GetChance()).toBeCloseTo(0.6)
			pity:SetCount(9) -- roll 10: hard pity
			expect(pity:GetChance()).toBe(1)
		end)

		it("guarantees success on the hard pity roll", function()
			local pity = WeightedRandom.pity(config, function()
				return 0.9999 -- would normally never succeed
			end)
			local rolls = 0
			repeat
				rolls += 1
			until pity:Roll() or rolls > 100
			expect(rolls).toBe(10)
			expect(pity:GetCount()).toBe(0)
		end)

		it("counts failures and resets on success", function()
			local pity = WeightedRandom.pity({ baseChance = 0.5, hardPity = 100 }, T.sequenceRng({ 0.9, 0.9, 0.1 }))
			expect(pity:Roll()).toBe(false)
			expect(pity:Roll()).toBe(false)
			expect(pity:GetCount()).toBe(2)
			expect(pity:Roll()).toBe(true)
			expect(pity:GetCount()).toBe(0)
		end)

		it("never exceeds a chance of 1 and supports hardPity = 1", function()
			local pity = WeightedRandom.pity({ baseChance = 0.9, softPityStart = 1, softPityStep = 5, hardPity = 50 })
			expect(pity:GetChance()).toBe(1)
			local always = WeightedRandom.pity({ baseChance = 0, hardPity = 1 })
			expect(always:Roll()).toBe(true)
		end)

		it("can resume from a saved count", function()
			local pity = WeightedRandom.pity(config, nil, 9)
			expect(pity:GetCount()).toBe(9)
			expect(pity:Roll()).toBe(true)
			pity:SetCount(5)
			pity:Reset()
			expect(pity:GetCount()).toBe(0)
		end)

		it("has a sane long-run success rate", function()
			local pity = WeightedRandom.pity(config, T.seededRng(2024))
			local successes, rolls = 0, 50000
			for _ = 1, rolls do
				if pity:Roll() then
					successes += 1
				end
			end
			local rate = successes / rolls
			expect(rate > 0.1).toBe(true) -- pity must raise it above the base chance
			expect(rate < 0.3).toBe(true)
		end)

		it("validates its config", function()
			expect(function()
				WeightedRandom.pity({ baseChance = 2, hardPity = 10 })
			end).toThrow("baseChance")
			expect(function()
				WeightedRandom.pity({ baseChance = 0.1, hardPity = 0 })
			end).toThrow("hardPity")
			expect(function()
				WeightedRandom.pity({ baseChance = 0.1, hardPity = 10, softPityStart = 11, softPityStep = 0.1 })
			end).toThrow("softPityStart")
			expect(function()
				WeightedRandom.pity(config):SetCount(-1)
			end).toThrow("count")
		end)
	end)
end)
