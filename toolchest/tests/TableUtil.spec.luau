--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local TableUtil = require("../src/TableUtil")

local function sorted(list)
	local copy = table.clone(list)
	table.sort(copy)
	return copy
end

describe("TableUtil", function()
	describe("checks", function()
		it("isArray", function()
			expect(TableUtil.isArray({})).toBe(true)
			expect(TableUtil.isArray({ 1, 2, 3 })).toBe(true)
			expect(TableUtil.isArray({ a = 1 })).toBe(false)
			expect(TableUtil.isArray({ 1, 2, nil, 4 })).toBe(false)
			expect(TableUtil.isArray({ [2] = "x" })).toBe(false)
			expect(TableUtil.isArray({ 1, 2, a = 3 })).toBe(false)
			expect(TableUtil.isArray("nope")).toBe(false)
		end)

		it("isEmpty and count", function()
			expect(TableUtil.isEmpty({})).toBe(true)
			expect(TableUtil.isEmpty({ a = 1 })).toBe(false)
			expect(TableUtil.count({ a = 1, b = 2, 3 })).toBe(3)
			expect(TableUtil.count({})).toBe(0)
		end)
	end)

	describe("copying", function()
		it("shallowCopy copies one level", function()
			local inner = { 1 }
			local original = { a = 1, inner = inner }
			local copy = TableUtil.shallowCopy(original)
			expect(copy).toNotBe(original)
			expect(copy.inner).toBe(inner)
			copy.a = 2
			expect(original.a).toBe(1)
		end)

		it("deepCopy copies every level", function()
			local original = { a = { b = { c = 1 } }, list = { 1, 2, { 3 } } }
			local copy = TableUtil.deepCopy(original)
			expect(copy).toEqual(original)
			expect(copy.a.b).toNotBe(original.a.b)
			copy.a.b.c = 99
			copy.list[3][1] = 99
			expect(original.a.b.c).toBe(1)
			expect(original.list[3][1]).toBe(3)
		end)

		it("deepCopy handles cycles and shared references", function()
			local original = { name = "root" }
			original.self = original
			local shared = { 1 }
			original.x = shared
			original.y = shared
			local copy = TableUtil.deepCopy(original)
			expect(copy.self).toBe(copy)
			expect(copy).toNotBe(original)
			expect(copy.x).toBe(copy.y)
			expect(copy.x).toNotBe(shared)
		end)

		it("deepCopy keeps metatables and non-table values", function()
			local class = { __index = {
				hello = function()
					return "hi"
				end,
			} }
			local object = setmetatable({ n = 1 }, class)
			local copy = TableUtil.deepCopy(object)
			expect(getmetatable(copy)).toBe(class)
			expect(copy:hello()).toBe("hi")
			expect(TableUtil.deepCopy(5)).toBe(5)
			expect(TableUtil.deepCopy("s")).toBe("s")
			expect(TableUtil.deepCopy(nil)).toBeNil()
		end)
	end)

	describe("deepEqual", function()
		it("compares structure", function()
			expect(TableUtil.deepEqual({ 1, { 2 } }, { 1, { 2 } })).toBe(true)
			expect(TableUtil.deepEqual({ a = 1 }, { a = 1, b = 2 })).toBe(false)
			expect(TableUtil.deepEqual({ a = 1, b = 2 }, { a = 1 })).toBe(false)
			expect(TableUtil.deepEqual({ a = { b = 1 } }, { a = { b = 2 } })).toBe(false)
			expect(TableUtil.deepEqual(1, 1)).toBe(true)
			expect(TableUtil.deepEqual({}, 1)).toBe(false)
			expect(TableUtil.deepEqual("a", "b")).toBe(false)
		end)

		it("treats NaN as equal to NaN", function()
			expect(TableUtil.deepEqual({ 0 / 0 }, { 0 / 0 })).toBe(true)
			expect(TableUtil.deepEqual(0 / 0, 1)).toBe(false)
		end)

		it("handles cycles", function()
			local a = { v = 1 }
			a.me = a
			local b = { v = 1 }
			b.me = b
			expect(TableUtil.deepEqual(a, b)).toBe(true)
			b.v = 2
			expect(TableUtil.deepEqual(a, b)).toBe(false)
		end)
	end)

	describe("deepFreeze", function()
		it("freezes nested tables and returns the same table", function()
			local config = { a = { b = { 1, 2 } } }
			expect(TableUtil.deepFreeze(config)).toBe(config)
			expect(table.isfrozen(config)).toBe(true)
			expect(table.isfrozen(config.a)).toBe(true)
			expect(table.isfrozen(config.a.b)).toBe(true)
			expect(function()
				config.a.b[1] = 5
			end).toThrow()
		end)

		it("copes with cycles and already frozen tables", function()
			local a = {}
			a.me = a
			TableUtil.deepFreeze(a)
			expect(table.isfrozen(a)).toBe(true)
			local pre = table.freeze({ inner = {} })
			TableUtil.deepFreeze(pre)
			expect(table.isfrozen(pre.inner)).toBe(true)
		end)
	end)

	describe("dictionaries", function()
		it("keys and values", function()
			local dict = { a = 1, b = 2, c = 3 }
			expect(sorted(TableUtil.keys(dict))).toEqual({ "a", "b", "c" })
			expect(sorted(TableUtil.values(dict))).toEqual({ 1, 2, 3 })
		end)

		it("mapValues and filterValues", function()
			local dict = { a = 1, b = 2, c = 3 }
			expect(TableUtil.mapValues(dict, function(v, k)
				return k .. v
			end)).toEqual({ a = "a1", b = "b2", c = "c3" })
			expect(TableUtil.filterValues(dict, function(v)
				return v >= 2
			end)).toEqual({ b = 2, c = 3 })
		end)

		it("merge: later tables win and inputs are untouched", function()
			local a = { x = 1, y = 1 }
			local b = { y = 2, z = 2 }
			local merged = TableUtil.merge(a, b, { z = 3 })
			expect(merged).toEqual({ x = 1, y = 2, z = 3 })
			expect(a).toEqual({ x = 1, y = 1 })
		end)

		it("deepMerge merges nested dictionaries, replaces arrays, never aliases", function()
			local base = { audio = { music = 1, sfx = 1 }, keys = { "a", "b" }, name = "base" }
			local override = { audio = { sfx = 0.5 }, keys = { "z" }, extra = { deep = true } }
			local result = TableUtil.deepMerge(base, override)
			expect(result).toEqual({
				audio = { music = 1, sfx = 0.5 },
				keys = { "z" },
				name = "base",
				extra = { deep = true },
			})
			expect(base.audio.sfx).toBe(1) -- inputs untouched
			result.extra.deep = false
			result.audio.music = 9
			expect(override.extra.deep).toBe(true)
			expect(base.audio.music).toBe(1)
		end)
	end)

	describe("arrays", function()
		it("map / filter / reduce", function()
			expect(TableUtil.map({ 1, 2, 3 }, function(v, i)
				return v * i
			end)).toEqual({ 1, 4, 9 })
			expect(TableUtil.filter({ 1, 2, 3, 4, 5 }, function(v)
				return v % 2 == 1
			end)).toEqual({ 1, 3, 5 })
			expect(TableUtil.reduce({ 1, 2, 3, 4 }, function(acc, v)
				return acc + v
			end, 0)).toBe(10)
			expect(TableUtil.reduce({}, function(acc)
				return acc
			end, "init")).toBe("init")
		end)

		it("find and contains", function()
			local value, index = TableUtil.find({ 5, 8, 12 }, function(v)
				return v > 6
			end)
			expect(value).toBe(8)
			expect(index).toBe(2)
			local missing, missingIndex = TableUtil.find({ 1 }, function()
				return false
			end)
			expect(missing).toBeNil()
			expect(missingIndex).toBeNil()
			expect(TableUtil.contains({ "a", "b" }, "b")).toBe(true)
			expect(TableUtil.contains({ "a", "b" }, "c")).toBe(false)
		end)

		it("unique keeps the first occurrence and order", function()
			expect(TableUtil.unique({ 3, 1, 3, 2, 1 })).toEqual({ 3, 1, 2 })
			expect(TableUtil.unique({})).toEqual({})
		end)

		it("reverse", function()
			expect(TableUtil.reverse({ 1, 2, 3 })).toEqual({ 3, 2, 1 })
			expect(TableUtil.reverse({})).toEqual({})
		end)

		it("chunk", function()
			expect(TableUtil.chunk({ 1, 2, 3, 4, 5 }, 2)).toEqual({ { 1, 2 }, { 3, 4 }, { 5 } })
			expect(TableUtil.chunk({ 1, 2, 3 }, 3)).toEqual({ { 1, 2, 3 } })
			expect(TableUtil.chunk({ 1, 2 }, 10)).toEqual({ { 1, 2 } })
			expect(TableUtil.chunk({}, 2)).toEqual({})
			expect(function()
				TableUtil.chunk({ 1 }, 0)
			end).toThrow("size")
		end)

		it("groupBy", function()
			local groups = TableUtil.groupBy({ 1, 2, 3, 4, 5 }, function(v)
				return if v % 2 == 0 then "even" else "odd"
			end)
			expect(groups).toEqual({ odd = { 1, 3, 5 }, even = { 2, 4 } })
		end)
	end)

	describe("randomness", function()
		it("shuffle returns a permutation and leaves the input alone", function()
			local input = {}
			for i = 1, 50 do
				input[i] = i
			end
			local copy = table.clone(input)
			local result = TableUtil.shuffle(input, T.seededRng(5))
			expect(input).toEqual(copy)
			expect(sorted(result)).toEqual(copy)
			expect(result).toNotBe(input)
			expect(TableUtil.deepEqual(result, copy)).toBe(false) -- 1 in 50! chance of a false failure
		end)

		it("shuffle is deterministic for a seed and in-place variant mutates", function()
			local a = TableUtil.shuffle({ 1, 2, 3, 4, 5, 6 }, T.seededRng(8))
			local b = TableUtil.shuffle({ 1, 2, 3, 4, 5, 6 }, T.seededRng(8))
			expect(a).toEqual(b)
			local array = { 1, 2, 3, 4, 5, 6 }
			expect(TableUtil.shuffleInPlace(array, T.seededRng(8))).toBe(array)
			expect(array).toEqual(a)
		end)

		it("shuffle is roughly uniform", function()
			local rng = T.seededRng(77)
			local firstCounts = { 0, 0, 0 }
			for _ = 1, 30000 do
				local result = TableUtil.shuffle({ 1, 2, 3 }, rng)
				firstCounts[result[1]] += 1
			end
			for i = 1, 3 do
				expect(math.abs(firstCounts[i] / 30000 - 1 / 3) < 0.02).toBe(true)
			end
		end)

		it("shuffle copes with tiny arrays and an rng that returns 1", function()
			expect(TableUtil.shuffle({}, T.seededRng(1))).toEqual({})
			expect(TableUtil.shuffle({ 1 }, T.seededRng(1))).toEqual({ 1 })
			local result = TableUtil.shuffle({ 1, 2, 3 }, function()
				return 1
			end)
			expect(sorted(result)).toEqual({ 1, 2, 3 })
		end)

		it("sample", function()
			expect(TableUtil.sample({}, T.seededRng(1))).toBeNil()
			expect(TableUtil.sample({ "a", "b", "c" }, function()
				return 0
			end)).toBe("a")
			expect(TableUtil.sample({ "a", "b", "c" }, function()
				return 0.5
			end)).toBe("b")
			expect(TableUtil.sample({ "a", "b", "c" }, function()
				return 1 -- invalid rng value must not go out of range
			end)).toBe("c")
		end)
	end)

	describe("deepMerge edge cases", function()
		it("an empty table never erases existing settings", function()
			local base = { audio = { music = 1 }, keys = { "a" } }
			expect(TableUtil.deepMerge(base, { audio = {} })).toEqual(base)
			expect(TableUtil.deepMerge(base, {})).toEqual(base)
		end)

		it("a non-empty array replaces the old value completely", function()
			expect(TableUtil.deepMerge({ keys = { "a", "b", "c" } }, { keys = { "z" } })).toEqual({ keys = { "z" } })
		end)

		it("a dictionary can replace a scalar and vice versa", function()
			expect(TableUtil.deepMerge({ a = 1 }, { a = { b = 2 } })).toEqual({ a = { b = 2 } })
			expect(TableUtil.deepMerge({ a = { b = 2 } }, { a = 1 })).toEqual({ a = 1 })
		end)
	end)
end)
