--!strict
--[=[
	Toolchest: small, dependency-free, fully typed Luau modules for Roblox.

	You can require the whole package:

		local Toolchest = require(ReplicatedStorage.Packages.Toolchest)
		local signal: Toolchest.Signal<string> = Toolchest.Signal.new()

	or just the module you need:

		local Signal = require(ReplicatedStorage.Packages.Toolchest.Signal)
		local signal: Signal.Signal<string> = Signal.new()

	Every module is standalone, so you may also copy a single file into your game.
]=]

local Format = require(script.Format)
local Janitor = require(script.Janitor)
local RateLimiter = require(script.RateLimiter)
local Retry = require(script.Retry)
local Signal = require(script.Signal)
local StateMachine = require(script.StateMachine)
local TableUtil = require(script.TableUtil)
local Validate = require(script.Validate)
local WeightedRandom = require(script.WeightedRandom)

export type Signal<T...> = Signal.Signal<T...>
export type Connection = Signal.Connection
export type Janitor = Janitor.Janitor
export type Checker = Validate.Checker
export type RateLimiter = RateLimiter.RateLimiter
export type RetryOptions = Retry.Options
export type RetryResult<T> = Retry.Result<T>
export type WeightedTable<T> = WeightedRandom.WeightedTable<T>
export type Pity = WeightedRandom.Pity
export type StateMachine = StateMachine.StateMachine

return {
	Signal = Signal,
	Janitor = Janitor,
	Validate = Validate,
	RateLimiter = RateLimiter,
	Retry = Retry,
	WeightedRandom = WeightedRandom,
	Format = Format,
	TableUtil = TableUtil,
	StateMachine = StateMachine,
}
