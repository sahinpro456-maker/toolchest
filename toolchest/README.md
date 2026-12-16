# Toolchest

**Small, dependency-free, fully typed Luau modules for Roblox.**
The utilities almost every game ends up rewriting, written once, tested properly and documented.

[Türkçe README](README.tr.md) · [API reference](docs/API.md) · [Changelog](CHANGELOG.md)

| Module | What it does |
| --- | --- |
| **Signal** | Typed events. Reuses threads, isolates errors, safe to disconnect while firing. |
| **Janitor** | Clean up connections, instances, threads and functions in one call. |
| **Validate** | Schema checks for RemoteEvent / RemoteFunction input (never trust the client). |
| **RateLimiter** | Token-bucket rate limiting and cooldowns, per player or any key. |
| **Retry** | Retry DataStore / HTTP calls with exponential backoff and jitter. |
| **WeightedRandom** | Loot tables and "pity" counters (gacha-style guarantees). |
| **Format** | `1.5K`, `1,234,567`, `1:02:05`, `1h 2m 5s`, `22nd`. |
| **TableUtil** | deepCopy, deepMerge, deepEqual, deepFreeze, shuffle, chunk, groupBy and more. |
| **StateMachine** | Finite state machine with validated transitions and hooks. |

## Why Toolchest?

- **Standalone modules.** No module requires another. Install the whole package or copy one file.
- **`--!strict` and fully typed.** `Signal<string, number>`, `Result<T>` unions, generics that keep your types.
- **Deterministic and tested.** Randomness, time and waiting are injectable, so the logic runs in unit tests (180+ tests including randomised model-based tests, run under [Lune](https://lune-org.github.io/docs) in CI).
- **Fails loudly.** Misuse raises clear errors at the call site. Cleanup and callback errors are reported, never swallowed.
- **Server-safety first.** `Validate`, `RateLimiter` and server-side `WeightedRandom` exist because exploiters can fire any remote with any data. Defaults are secure: size limits on strings / arrays / maps, NaN-proof `Vector3` / `CFrame` checks.

## Installation

### Wally

```toml
[dependencies]
Toolchest = "your-wally-username/toolchest@0.1.0"
```

### Rojo / manual

Copy the `src` folder into your project as `Toolchest` (for example `ReplicatedStorage/Packages/Toolchest`).
The included `default.project.json` maps `src` to a `Toolchest` module.

### Just one module

Every file in `src/` works alone. Copy `Signal.luau` into your game and `require` it. Nothing else needed.

## Quick start

```lua
local Toolchest = require(ReplicatedStorage.Packages.Toolchest)
local Signal, Janitor, Validate = Toolchest.Signal, Toolchest.Janitor, Toolchest.Validate
```

For full type information in your editor, require the module you need directly:

```lua
local Signal = require(ReplicatedStorage.Packages.Toolchest.Signal)
local scored: Signal.Signal<Player, number> = Signal.new()
```

### Secure a RemoteEvent (Validate + RateLimiter)

```lua
local V = Toolchest.Validate
local RateLimiter = Toolchest.RateLimiter

local buyRequest = V.object({
	itemId = V.string(1, 40),
	quantity = V.integer(1, 99),
})
local limiter = RateLimiter.new({ capacity = 5, refillPerSecond = 1 })

buyRemote.OnServerEvent:Connect(function(player, payload)
	if not limiter:Consume(player) then
		return -- too many requests
	end
	local ok, err = buyRequest(payload)
	if not ok then
		warn(player.Name, err) -- "value.quantity: expected integer, got string"
		return
	end
	-- payload.itemId and payload.quantity are now safe to use
end)

Players.PlayerRemoving:Connect(function(player)
	limiter:Remove(player) -- important, or the Player stays in memory
end)
```

### Clean up everything at once (Janitor)

```lua
local janitor = Janitor.new()
janitor:Add(RunService.Heartbeat:Connect(update))
local effect = janitor:Add(Instance.new("Part"))
janitor:Add(function() print("cleaned") end)

janitor:Destroy() -- disconnects, destroys the part, prints "cleaned"
```

### Load data safely (Retry)

```lua
local result = Toolchest.Retry.run(function()
	return store:GetAsync(key)
end, { attempts = 5, baseDelay = 1 })

if result.ok then
	print("loaded", result.value)
else
	warn("could not load after", result.attempts, "attempts:", result.error)
end
```

### Loot with a guaranteed drop (WeightedRandom)

```lua
local random = Random.new()
local rng = function() return random:NextNumber() end

local loot = Toolchest.WeightedRandom.new({
	{ item = "Common", weight = 70 },
	{ item = "Rare", weight = 25 },
	{ item = "Legendary", weight = 5 },
}, rng)
print(loot:Roll(), loot:GetProbability("Rare")) --> e.g. "Common" 0.25

-- A 1% item that is guaranteed by roll 90, with rising odds from roll 75
local pity = Toolchest.WeightedRandom.pity(
	{ baseChance = 0.01, softPityStart = 75, softPityStep = 0.06, hardPity = 90 },
	rng,
	savedCount -- load the counter from the player's data
)
if pity:Roll() then grantLegendary() end
```

### Readable numbers (Format)

```lua
local Format = Toolchest.Format
Format.abbreviate(1_250_000) --> "1.3M"
Format.commas(1234567)       --> "1,234,567"
Format.commas(1234567.5, ".", ",") --> "1.234.567,5"  (Turkish style)
Format.clock(3725)           --> "1:02:05"
Format.duration(3725)        --> "1h 2m 5s"
Format.parseAbbreviated("2.5k") --> 2500
```

### State machine

```lua
local machine = Toolchest.StateMachine.new({
	initial = "Idle",
	states = {
		Idle = { transitions = { "Attack", "Stunned" } },
		Attack = { transitions = { "Idle", "Stunned" }, onEnter = startSwing },
		Stunned = { transitions = { "Idle" } },
	},
})
machine:Transition("Attack") --> true
machine:Transition("Idle")   --> true
machine:Transition("Dead")   --> false (no such state)
```

A complete, commented server script is in [`examples/SecureShop.server.luau`](examples/SecureShop.server.luau).
More in the [API reference](docs/API.md).

## Design notes

- **Server authority.** Anything that decides money, loot or damage must run on the server. `Validate`,
  `RateLimiter` and `WeightedRandom` are designed for that.
- **Injected randomness and time.** Functions take `rng: () -> number` (returns `[0, 1)`) and `clock` / `wait`
  options. In a game you pass a `Random` object or `os.clock`; in tests you pass a fake.
- **No hidden global state** except `Signal`'s shared thread pool and its optional error handler.

## Development

```sh
lune run tests/run    # run the tests
stylua src tests      # format
```

See [CONTRIBUTING.md](CONTRIBUTING.md). The type checker setup and the CI workflow live in `.github/workflows/ci.yml`.

## License

[MIT](LICENSE)
