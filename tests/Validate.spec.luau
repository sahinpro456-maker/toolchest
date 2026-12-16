--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local V = require("../src/Validate")

local function ok(checker, value)
	local passed, err = checker(value)
	if not passed then
		error(`expected valid, got: {err}`, 2)
	end
end

local function bad(checker, value, fragment)
	local passed, err = checker(value)
	if passed then
		error("expected invalid, but it passed", 2)
	end
	if fragment then
		expect(err).toContain(fragment)
	end
end

describe("Validate", function()
	describe("number", function()
		it("accepts numbers in range and rejects others", function()
			local checker = V.number(0, 10)
			ok(checker, 0)
			ok(checker, 5.5)
			ok(checker, 10)
			bad(checker, -1, ">= 0")
			bad(checker, 11, "<= 10")
			bad(checker, "5", "expected number, got string")
			bad(checker, nil, "got nil")
		end)

		it("rejects NaN and infinity", function()
			local checker = V.number()
			bad(checker, 0 / 0, "finite")
			bad(checker, math.huge, "finite")
			bad(checker, -math.huge, "finite")
		end)
	end)

	describe("integer", function()
		it("only accepts whole numbers", function()
			local checker = V.integer(1, 99)
			ok(checker, 1)
			ok(checker, 99)
			bad(checker, 1.5, "integer")
			bad(checker, 0, ">= 1")
			bad(checker, 100, "<= 99")
			bad(checker, math.huge, "integer")
			bad(checker, 0 / 0, "integer")
		end)
	end)

	describe("string", function()
		it("checks length in characters", function()
			local checker = V.string(1, 5)
			ok(checker, "a")
			ok(checker, "hello")
			ok(checker, "çöğüş") -- 5 characters, 10 bytes
			bad(checker, "", "too short")
			bad(checker, "toolong", "too long")
			bad(checker, 5, "expected string")
		end)

		it("rejects invalid UTF-8", function()
			bad(V.string(), "\xff\xfe", "UTF-8")
		end)

		it("rejects huge strings without scanning them", function()
			bad(V.string(0, 10), string.rep("a", 1000), "too long")
		end)
	end)

	describe("boolean / literal / any", function()
		it("boolean", function()
			ok(V.boolean(), true)
			ok(V.boolean(), false)
			bad(V.boolean(), 1)
		end)

		it("literal accepts only listed values", function()
			local checker = V.literal("sword", "bow", 3)
			ok(checker, "sword")
			ok(checker, 3)
			bad(checker, "axe", `"sword", "bow", 3`)
		end)

		it("any accepts everything", function()
			ok(V.any(), nil)
			ok(V.any(), {})
		end)
	end)

	describe("optional / oneOf", function()
		it("optional allows nil", function()
			local checker = V.optional(V.integer())
			ok(checker, nil)
			ok(checker, 3)
			bad(checker, "x")
		end)

		it("oneOf accepts any matching checker", function()
			local checker = V.oneOf(V.string(), V.integer())
			ok(checker, "a")
			ok(checker, 4)
			bad(checker, true, "did not match")
		end)
	end)

	describe("array", function()
		it("validates items and reports the index", function()
			local checker = V.array(V.integer(), 3)
			ok(checker, {})
			ok(checker, { 1, 2, 3 })
			bad(checker, { 1, 2, "x" }, "value[3]")
			bad(checker, { 1, 2, 3, 4 }, "too long")
			bad(checker, "nope", "expected array")
		end)

		it("rejects holes and non-index keys", function()
			local checker = V.array(V.any())
			bad(checker, { 1, 2, nil, 4 }, "holes")
			bad(checker, { 1, 2, extra = true }, "non-index key")
			bad(checker, { [1.5] = true }, "non-index key")
			bad(checker, { [0] = true }, "non-index key")
		end)
	end)

	describe("object", function()
		local shape = V.object({
			itemId = V.string(1, 20),
			quantity = V.integer(1, 99),
			note = V.optional(V.string(0, 10)),
		})

		it("accepts valid payloads", function()
			ok(shape, { itemId = "sword", quantity = 2 })
			ok(shape, { itemId = "sword", quantity = 2, note = "hi" })
		end)

		it("reports the path of the first problem", function()
			bad(shape, { itemId = "sword", quantity = "2" }, "value.quantity: expected integer")
			bad(shape, { quantity = 2 }, "value.itemId")
			bad(shape, 5, "expected table")
		end)

		it("rejects unknown keys unless allowed", function()
			bad(shape, { itemId = "a", quantity = 1, hacked = true }, "unexpected key 'hacked'")
			bad(shape, { itemId = "a", quantity = 1, [1] = "x" }, "unexpected key '1'")
			local loose = V.object({ a = V.number() }, true)
			ok(loose, { a = 1, b = 2 })
		end)

		it("nests", function()
			local checker = V.object({ pos = V.object({ x = V.number(), y = V.number() }) })
			ok(checker, { pos = { x = 1, y = 2 } })
			bad(checker, { pos = { x = 1, y = "2" } }, "value.pos.y")
		end)
	end)

	describe("map", function()
		it("checks keys, values and size", function()
			local checker = V.map(V.string(1, 5), V.integer(0), 2)
			ok(checker, {})
			ok(checker, { a = 1, b = 2 })
			bad(checker, { a = 1, b = 2, c = 3 }, "too many entries")
			bad(checker, { a = -1 }, ">= 0")
			bad(checker, { toolongkey = 1 }, "(key)")
		end)
	end)

	describe("typeOf / custom / check / assert", function()
		it("typeOf uses typeof", function()
			ok(V.typeOf("string"), "x")
			bad(V.typeOf("Vector3"), "x", "expected Vector3")
		end)

		it("custom runs your predicate", function()
			local even = V.custom(function(v)
				return type(v) == "number" and v % 2 == 0
			end, "must be even")
			ok(even, 4)
			bad(even, 3, "must be even")
		end)

		it("instance rejects non-instances", function()
			bad(V.instance("Part"), {}, "expected Instance")
		end)

		it("check returns the result", function()
			local passed, err = V.check(V.integer(), "x")
			expect(passed).toBe(false)
			expect(err).toContain("expected integer")
		end)

		it("assert raises with the label as the path", function()
			expect(function()
				V.assert(V.integer(), "x", "payload.count")
			end).toThrow("payload.count: expected integer")
			expect(function()
				V.assert(V.integer(), 3)
			end).toNotThrow()
		end)
	end)

	describe("secure defaults", function()
		it("limits strings, arrays and maps to 1000 unless told otherwise", function()
			bad(V.string(), string.rep("a", 1001), "max 1000")
			ok(V.string(), string.rep("a", 1000))
			ok(V.string(0, math.huge), string.rep("a", 5000))

			local many = {}
			for i = 1, 1001 do
				many[i] = i
			end
			bad(V.array(V.integer()), many, "max 1000")
			ok(V.array(V.integer(), math.huge), many)

			local dict = {}
			for i = 1, 1001 do
				dict["k" .. i] = i
			end
			bad(V.map(V.string(), V.integer()), dict, "max 1000")
			ok(V.map(V.string(), V.integer(), math.huge), dict)
		end)

		it("reports object errors in a deterministic (alphabetical) order", function()
			local checker = V.object({
				zeta = V.integer(),
				alpha = V.integer(),
				middle = V.integer(),
			})
			for _ = 1, 20 do
				bad(checker, {}, "value.alpha")
			end
		end)
	end)
end)
