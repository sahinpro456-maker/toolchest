--!strict
--[=[
	Format: turn numbers and times into text players can read.

	```lua
	Format.commas(1234567)        --> "1,234,567"
	Format.abbreviate(1250)       --> "1.3K"   (rounds half up)
	Format.abbreviate(1_500_000)  --> "1.5M"
	Format.clock(3725)            --> "1:02:05"
	Format.duration(3725)         --> "1h 2m 5s"
	Format.parseAbbreviated("2.5k") --> 2500
	Format.ordinal(22)            --> "22nd"
	```
]=]

local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

local SUFFIX_VALUES: { [string]: number } = {}
for index, suffix in SUFFIXES do
	if suffix ~= "" then
		SUFFIX_VALUES[string.lower(suffix)] = 1000 ^ (index - 1)
	end
end

local function isFinite(n: number): boolean
	return n == n and n ~= math.huge and n ~= -math.huge
end

local function roundHalfUp(n: number, decimals: number): number
	local scale = 10 ^ decimals
	return math.floor(n * scale + 0.5) / scale
end

local function trimZeros(text: string): string
	if string.find(text, ".", 1, true) then
		text = string.gsub(text, "0+$", "")
		text = string.gsub(text, "%.$", "")
	end
	return text
end

local function groupThousands(digits: string, separator: string): string
	local length = #digits
	local first = length % 3
	local parts: { string } = {}
	if first > 0 then
		table.insert(parts, string.sub(digits, 1, first))
	end
	for i = first + 1, length, 3 do
		table.insert(parts, string.sub(digits, i, i + 2))
	end
	return table.concat(parts, separator)
end

--- 1234567.5 -> "1,234,567.5". Separators can be changed, e.g. commas(n, ".", ",") for Turkish style.
function Format.commas(n: number, thousandsSeparator: string?, decimalSeparator: string?): string
	if not isFinite(n) then
		return tostring(n)
	end

	local fixed = string.format("%.10f", math.abs(n))
	local integerPart, fraction = string.match(fixed, "^(%d+)%.(%d*)$")
	assert(integerPart ~= nil and fraction ~= nil, "Format.commas: unexpected number format")
	fraction = string.gsub(fraction, "0+$", "")

	local result = groupThousands(integerPart, thousandsSeparator or ",")
	if #fraction > 0 then
		result ..= (decimalSeparator or ".") .. fraction
	end

	local isZero = integerPart:match("^0+$") ~= nil and #fraction == 0
	if n < 0 and not isZero then
		result = "-" .. result
	end
	return result
end

--- 1500 -> "1.5K". `decimals` is the maximum number of decimals (default 1).
function Format.abbreviate(n: number, decimals: number?): string
	if not isFinite(n) then
		return tostring(n)
	end
	local places = decimals or 1
	local sign = if n < 0 then "-" else ""
	local scaled = math.abs(n)
	local tier = 1
	local maxTier = #SUFFIXES

	while scaled >= 1000 and tier < maxTier do
		scaled /= 1000
		tier += 1
	end

	local rounded = roundHalfUp(scaled, places)
	-- 999.96 rounds to 1000.0 and must become "1K", not "1000"
	if rounded >= 1000 and tier < maxTier then
		rounded = roundHalfUp(scaled / 1000, places)
		tier += 1
	end

	local text = trimZeros(string.format(`%.{places}f`, rounded))
	if text == "0" then
		sign = ""
	end
	return sign .. text .. SUFFIXES[tier]
end

--- "2.5k" / "1M" / "3 B" -> number. Returns nil if the text is not understood.
function Format.parseAbbreviated(text: string): number?
	local cleaned = string.gsub(text, "[,%s]", "")
	local number, suffix = string.match(cleaned, "^([%+%-]?%d*%.?%d+)(%a*)$")
	if number == nil or suffix == nil then
		return nil
	end
	local value = tonumber(number)
	if value == nil then
		return nil
	end
	if suffix == "" then
		return value
	end
	local multiplier = SUFFIX_VALUES[string.lower(suffix)]
	if multiplier == nil then
		return nil
	end
	return value * multiplier
end

--- 3725 -> "1:02:05", 125 -> "2:05" (hours only appear when needed).
function Format.clock(seconds: number): string
	local total = math.max(0, math.floor(if isFinite(seconds) then seconds else 0))
	local hours = total // 3600
	local minutes = (total % 3600) // 60
	local secs = total % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, minutes, secs)
	end
	return string.format("%d:%02d", minutes, secs)
end

--- 90061 -> "1d 1h 1m 1s". Zero units are skipped. `maxUnits` limits how many are shown.
function Format.duration(seconds: number, maxUnits: number?): string
	local total = math.max(0, math.floor(if isFinite(seconds) then seconds else 0))
	local units: { { number | string } } = {
		{ 86400, "d" },
		{ 3600, "h" },
		{ 60, "m" },
		{ 1, "s" },
	}

	local parts: { string } = {}
	local remaining = total
	for _, unit in units do
		local size = unit[1] :: number
		local label = unit[2] :: string
		local amount = remaining // size
		remaining -= amount * size
		if amount > 0 then
			table.insert(parts, `{amount}{label}`)
			if maxUnits ~= nil and #parts >= maxUnits then
				break
			end
		end
	end

	if #parts == 0 then
		return "0s"
	end
	return table.concat(parts, " ")
end

--- ordinal(1) -> "1st", ordinal(12) -> "12th", ordinal(23) -> "23rd".
function Format.ordinal(n: number): string
	local whole = math.floor(math.abs(n))
	local lastTwo = whole % 100
	local suffix = "th"
	if lastTwo < 11 or lastTwo > 13 then
		local last = whole % 10
		if last == 1 then
			suffix = "st"
		elseif last == 2 then
			suffix = "nd"
		elseif last == 3 then
			suffix = "rd"
		end
	end
	return `{if n < 0 then "-" else ""}{whole}{suffix}`
end

--- plural(1, "coin") -> "1 coin", plural(3, "coin") -> "3 coins", plural(2, "child", "children").
function Format.plural(n: number, singular: string, pluralForm: string?): string
	local word = if n == 1 then singular else (pluralForm or singular .. "s")
	return `{Format.commas(n)} {word}`
end

return Format
