--!strict
-- Compile-time check of the public API. This file is never executed; CI only
-- type-checks it, so a typing regression in the library fails the build.
local Format = require("../../src/Format")
local Janitor = require("../../src/Janitor")
local RateLimiter = require("../../src/RateLimiter")
local Retry = require("../../src/Retry")
local Signal = require("../../src/Signal")
local StateMachine = require("../../src/StateMachine")
local TableUtil = require("../../src/TableUtil")
local Validate = require("../../src/Validate")
local WeightedRandom = require("../../src/WeightedRandom")

-- Signal: arguments are typed
local scored: Signal.Signal<string, number> = Signal.new()
scored:Connect(function(name: string, points: number)
	local _text: string = `{name}: {points}`
end)
scored:Fire("Sahin", 10)
local _name: string, _points: number = scored:Wait()
local connection: Signal.Connection = scored:Once(function() end)
connection:Disconnect()

local noArgs: Signal.Signal<> = Signal.new()
noArgs:Fire()

-- Janitor: Add returns the same type it was given
local janitor = Janitor.new()
local part = janitor:Add({ Destroy = function() end, Name = "x" })
local _partName: string = part.Name
janitor:Add(function() end)
janitor:Destroy()

-- Validate
local request = Validate.object({
	itemId = Validate.string(1, 20),
	quantity = Validate.integer(1, 99),
	note = Validate.optional(Validate.string()),
})
local _ok: boolean, _err: string? = request({})

-- RateLimiter
local limiter = RateLimiter.new({ capacity = 5, refillPerSecond = 1 })
local _allowed: boolean = limiter:Consume("key")
local cooldown = RateLimiter.cooldown(2)
local _wait: number = cooldown:GetRetryAfter("key")

-- Retry: the result is a discriminated union
local result = Retry.run(function(attempt: number): string
	return tostring(attempt)
end, { attempts = 3 })
if result.ok then
	local _value: string = result.value
else
	local _message: string = result.error
end

-- WeightedRandom keeps the item type
local loot = WeightedRandom.new({
	{ item = "Common", weight = 70 },
	{ item = "Rare", weight = 30 },
})
local _drop: string = loot:Roll()
local pity = WeightedRandom.pity({ baseChance = 0.01, hardPity = 90 })
local _won: boolean = pity:Roll()

-- Format
local _a: string = Format.abbreviate(1500)
local _b: number? = Format.parseAbbreviated("2K")

-- TableUtil keeps element types
local doubled: { number } = TableUtil.map({ 1, 2, 3 }, function(v: number)
	return v * 2
end)
local _firstBig: number? = TableUtil.find(doubled, function(v)
	return v > 2
end)
local _shuffled: { string } = TableUtil.shuffle({ "a", "b" })

-- StateMachine
local machine = StateMachine.new({
	initial = "Idle",
	states = {
		Idle = { transitions = { "Run" } },
		Run = { transitions = "*" },
	},
})
local _moved: boolean = machine:Transition("Run")
local unsubscribe = machine:OnChange(function(from: string, to: string, data: unknown) end)
unsubscribe()
