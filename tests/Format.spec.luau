--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Format = require("../src/Format")

describe("Format", function()
	describe("commas", function()
		it("groups thousands", function()
			expect(Format.commas(0)).toBe("0")
			expect(Format.commas(7)).toBe("7")
			expect(Format.commas(999)).toBe("999")
			expect(Format.commas(1000)).toBe("1,000")
			expect(Format.commas(1234567)).toBe("1,234,567")
			expect(Format.commas(123456789012)).toBe("123,456,789,012")
			expect(Format.commas(1e15)).toBe("1,000,000,000,000,000")
		end)

		it("handles negatives and decimals", function()
			expect(Format.commas(-1234.5)).toBe("-1,234.5")
			expect(Format.commas(1234.5)).toBe("1,234.5")
			expect(Format.commas(0.1 + 0.2)).toBe("0.3")
			expect(Format.commas(-0.00000000001)).toBe("0") -- no "-0"
		end)

		it("supports custom separators", function()
			expect(Format.commas(1234567.25, ".", ",")).toBe("1.234.567,25")
			expect(Format.commas(1234567, " ")).toBe("1 234 567")
		end)

		it("does not break on NaN / infinity", function()
			expect(Format.commas(math.huge)).toBe("inf")
			expect(Format.commas(0 / 0)).toContain("nan")
		end)
	end)

	describe("abbreviate", function()
		it("shortens large numbers", function()
			expect(Format.abbreviate(0)).toBe("0")
			expect(Format.abbreviate(7)).toBe("7")
			expect(Format.abbreviate(999)).toBe("999")
			expect(Format.abbreviate(1000)).toBe("1K")
			expect(Format.abbreviate(1500)).toBe("1.5K")
			expect(Format.abbreviate(1250)).toBe("1.3K")
			expect(Format.abbreviate(1234567)).toBe("1.2M")
			expect(Format.abbreviate(1e9)).toBe("1B")
			expect(Format.abbreviate(2.5e12)).toBe("2.5T")
			expect(Format.abbreviate(1e15)).toBe("1Qa")
		end)

		it("carries instead of showing 1000K", function()
			expect(Format.abbreviate(999999)).toBe("1M")
			expect(Format.abbreviate(999950)).toBe("1M")
			expect(Format.abbreviate(999949)).toBe("999.9K")
			expect(Format.abbreviate(999.96)).toBe("1K")
		end)

		it("supports decimals and negatives", function()
			expect(Format.abbreviate(1234567, 2)).toBe("1.23M")
			expect(Format.abbreviate(1234567, 0)).toBe("1M")
			expect(Format.abbreviate(-1500)).toBe("-1.5K")
			expect(Format.abbreviate(12.5)).toBe("12.5")
			expect(Format.abbreviate(-0.04)).toBe("0") -- no "-0"
		end)

		it("stays on the largest suffix for huge numbers", function()
			local text = Format.abbreviate(1e100)
			expect(string.sub(text, -2)).toBe("Dc")
		end)
	end)

	describe("parseAbbreviated", function()
		it("understands suffixes in any case", function()
			expect(Format.parseAbbreviated("2.5k")).toBe(2500)
			expect(Format.parseAbbreviated("1M")).toBe(1e6)
			expect(Format.parseAbbreviated("3 B")).toBe(3e9)
			expect(Format.parseAbbreviated("1.5qa")).toBe(1.5e15)
			expect(Format.parseAbbreviated("-2K")).toBe(-2000)
			expect(Format.parseAbbreviated(".5K")).toBe(500)
		end)

		it("understands plain numbers and thousands separators", function()
			expect(Format.parseAbbreviated("12")).toBe(12)
			expect(Format.parseAbbreviated("1,500")).toBe(1500)
			expect(Format.parseAbbreviated("  42  ")).toBe(42)
		end)

		it("returns nil for nonsense", function()
			expect(Format.parseAbbreviated("")).toBeNil()
			expect(Format.parseAbbreviated("abc")).toBeNil()
			expect(Format.parseAbbreviated("5x")).toBeNil()
			expect(Format.parseAbbreviated("1e5")).toBeNil()
			expect(Format.parseAbbreviated("K")).toBeNil()
			expect(Format.parseAbbreviated("5.")).toBeNil()
		end)

		it("round-trips with abbreviate", function()
			for _, n in { 1500, 2e6, 3.5e9, 7e12 } do
				expect(Format.parseAbbreviated(Format.abbreviate(n))).toBe(n)
			end
		end)
	end)

	describe("clock", function()
		it("formats as M:SS or H:MM:SS", function()
			expect(Format.clock(0)).toBe("0:00")
			expect(Format.clock(5)).toBe("0:05")
			expect(Format.clock(65)).toBe("1:05")
			expect(Format.clock(3599)).toBe("59:59")
			expect(Format.clock(3600)).toBe("1:00:00")
			expect(Format.clock(3725)).toBe("1:02:05")
		end)

		it("floors fractions and clamps bad input", function()
			expect(Format.clock(59.9)).toBe("0:59")
			expect(Format.clock(-5)).toBe("0:00")
			expect(Format.clock(0 / 0)).toBe("0:00")
			expect(Format.clock(math.huge)).toBe("0:00")
		end)
	end)

	describe("duration", function()
		it("skips zero units", function()
			expect(Format.duration(0)).toBe("0s")
			expect(Format.duration(59)).toBe("59s")
			expect(Format.duration(60)).toBe("1m")
			expect(Format.duration(3600)).toBe("1h")
			expect(Format.duration(3725)).toBe("1h 2m 5s")
			expect(Format.duration(90061)).toBe("1d 1h 1m 1s")
			expect(Format.duration(86400 + 5)).toBe("1d 5s")
		end)

		it("can limit the number of units", function()
			expect(Format.duration(90061, 2)).toBe("1d 1h")
			expect(Format.duration(3725, 1)).toBe("1h")
		end)

		it("handles negative and invalid values", function()
			expect(Format.duration(-10)).toBe("0s")
			expect(Format.duration(0 / 0)).toBe("0s")
		end)
	end)

	describe("ordinal / plural", function()
		it("ordinal", function()
			local expected = {
				[1] = "1st",
				[2] = "2nd",
				[3] = "3rd",
				[4] = "4th",
				[11] = "11th",
				[12] = "12th",
				[13] = "13th",
				[21] = "21st",
				[22] = "22nd",
				[23] = "23rd",
				[101] = "101st",
				[111] = "111th",
				[112] = "112th",
			}
			for n, text in expected do
				expect(Format.ordinal(n)).toBe(text)
			end
		end)

		it("plural", function()
			expect(Format.plural(1, "coin")).toBe("1 coin")
			expect(Format.plural(0, "coin")).toBe("0 coins")
			expect(Format.plural(3, "coin")).toBe("3 coins")
			expect(Format.plural(1234, "coin")).toBe("1,234 coins")
			expect(Format.plural(2, "child", "children")).toBe("2 children")
			expect(Format.plural(1, "child", "children")).toBe("1 child")
		end)
	end)
end)
