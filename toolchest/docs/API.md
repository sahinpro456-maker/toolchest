# API reference

Every module is standalone. `T...` means a pack of types. Methods use `:` (colon) syntax.

## Signal

```lua
local Signal = require(Toolchest.Signal)
local s: Signal.Signal<string, number> = Signal.new()
```

| Member | Description |
| --- | --- |
| `Signal.new<T...>()` | Creates a signal. |
| `Signal.is(value)` | True if `value` is a Signal. |
| `Signal.setErrorHandler(fn?)` | Replace how callback errors are reported (default: raised as a normal script error). `nil` restores the default. |
| `:Connect(fn) -> Connection` | Calls `fn` on every fire. |
| `:Once(fn) -> Connection` | Calls `fn` on the first fire only. |
| `:Wait() -> T...` | Yields until the next fire. |
| `:Fire(...)` | Runs callbacks immediately, in connection order. A failing callback does not stop the others. Connections made during a fire do not run for that fire. |
| `:DisconnectAll()` | Removes all connections. |
| `:GetConnectionCount() -> number` | |
| `:Destroy()` | Disconnects all; later `Fire`/`Connect` do nothing. Threads blocked in `:Wait()` are not resumed. |
| `Connection.Connected`, `:Disconnect()` | Safe to call more than once. |

## Janitor

| Member | Description |
| --- | --- |
| `Janitor.new()` | |
| `:Add(object, methodName?, key?) -> object` | Tracks `object`. Understands functions, RBXScriptConnections, Instances, threads and tables with `Destroy`/`destroy`/`Disconnect`/`Cleanup`. Anything else needs `methodName`. Same `key` replaces (and cleans) the previous task. |
| `:Get(key)` | Object stored under `key`. |
| `:Remove(object) -> boolean` | Cleans and forgets one object. |
| `:RemoveKey(key) -> boolean` | |
| `:GetCount() -> number` | |
| `:Cleanup()` | Cleans everything in reverse order. All tasks run even if some fail; then one combined error is raised. Reusable afterwards. |
| `:Destroy()` | `Cleanup`, then later `Add` calls clean their object immediately. |
| `:IsDestroyed() -> boolean` | |
| `:LinkToInstance(instance)` | Destroys the janitor when `instance` is destroyed. |

## Validate

A checker is `(value, path?) -> (ok: boolean, error: string?)`.

| Builder | Accepts |
| --- | --- |
| `any()` | Anything. |
| `boolean()` | `true` / `false`. |
| `number(min?, max?)` | Finite numbers (no NaN / infinity) in range. |
| `integer(min?, max?)` | Whole numbers in range. |
| `string(minLen?, maxLen = 1000)` | Valid UTF-8; length counted in characters. |
| `literal(...)` | Only the listed values. |
| `oneOf(...checkers)` | A value that passes any checker. |
| `optional(checker)` | `nil` or a value that passes `checker`. |
| `array(item, maxLength = 1000)` | Dense arrays; no holes, no extra keys. |
| `object(shape, allowExtraKeys?)` | Tables with exactly the keys of `shape`. |
| `map(keyChecker, valueChecker, maxSize = 1000)` | Dictionaries. |
| `vector3(maxMagnitude?)` | Vector3 with finite components (NaN / infinity rejected). |
| `cframe(maxPositionMagnitude?)` | CFrame whose 12 components are finite. |
| `typeOf(name)` | `typeof(value) == name` (e.g. `"Vector3"`). |
| `instance(className?)` | Instances, optionally `:IsA(className)`. |
| `custom(predicate, description)` | Your own rule. |
| `check(checker, value)` | Same as calling the checker. |
| `assert(checker, value, label?)` | Raises an error if invalid. |

Error messages include the path, for example `value.items[2].id: expected string, got number`.
Object fields are checked in alphabetical order, so messages are deterministic.

**Secure defaults:** `string`, `array` and `map` are limited to 1000 characters / items. Pass a number to
change the limit, or `math.huge` to disable it. NaN positions in `Vector3` / `CFrame` values are a classic
exploit (they break physics and distance checks), which is why `vector3` and `cframe` exist.

## RateLimiter

Token bucket: `capacity` tokens, refilled at `refillPerSecond`.

| Member | Description |
| --- | --- |
| `RateLimiter.new({ capacity, refillPerSecond, clock? })` | |
| `RateLimiter.cooldown(seconds, clock?)` | One use every `seconds`. |
| `:Consume(key, cost = 1) -> boolean` | Spends tokens if available. A refused call spends nothing. |
| `:Peek(key) -> number` | Tokens available now. |
| `:GetRetryAfter(key, cost = 1) -> number` | Seconds until allowed (`math.huge` if never). |
| `:Reset(key)` / `:Remove(key)` / `:Clear()` | Always `Remove` a player's key on `PlayerRemoving`. |
| `:Sweep() -> number` | Removes buckets that are full again. |
| `:GetTrackedCount() -> number` | |

## Retry

| Member | Description |
| --- | --- |
| `Retry.run(fn, options?) -> Result<T>` | Calls `fn(attempt)` until it succeeds or attempts run out. Result is `{ ok = true, value, attempts }` or `{ ok = false, error, attempts }`. |
| `Retry.computeDelay(attempt, options?, rng?) -> number` | The pure delay calculation. |

Options: `attempts = 5`, `baseDelay = 1`, `maxDelay = 30`, `factor = 2`, `jitter = 0.25`, `rng`, `wait`,
`shouldRetry(err, attempt) -> boolean`, `onRetry(err, attempt, delay)`.

## WeightedRandom

| Member | Description |
| --- | --- |
| `WeightedRandom.new(entries, rng?)` | `entries = { { item, weight } }`. Zero weights are never rolled. |
| `:Roll() -> item` / `:RollMany(n) -> { item }` | |
| `:GetProbability(item) -> number` | `0..1`. |
| `:GetTotalWeight() -> number` | |
| `WeightedRandom.pity(config, rng?, startCount?)` | `config = { baseChance, softPityStart?, softPityStep?, hardPity }`. |
| `pity:Roll() -> boolean` | Success resets the counter. |
| `pity:GetChance()` / `GetCount()` / `SetCount(n)` / `Reset()` | Save `GetCount()` in player data. |

`rng` returns a number in `[0, 1)`. Always roll on the server.

## Format

| Function | Example |
| --- | --- |
| `commas(n, thousandsSep?, decimalSep?)` | `1234567.5` → `"1,234,567.5"` |
| `abbreviate(n, decimals = 1)` | `1250` → `"1.3K"`, `999999` → `"1M"` |
| `parseAbbreviated(text) -> number?` | `"2.5k"` → `2500` |
| `clock(seconds)` | `3725` → `"1:02:05"` |
| `duration(seconds, maxUnits?)` | `3725` → `"1h 2m 5s"` |
| `ordinal(n)` | `22` → `"22nd"` |
| `plural(n, singular, plural?)` | `3, "coin"` → `"3 coins"` |

Suffixes: K, M, B, T, Qa, Qi, Sx, Sp, Oc, No, Dc.

## TableUtil

Nothing mutates its input unless the name ends in `InPlace`.

- Checks: `isArray`, `isEmpty`, `count`
- Copy / compare: `shallowCopy`, `deepCopy` (cycle-safe, shares metatables), `deepEqual` (cycle-safe, NaN equals NaN), `deepFreeze`
- Dictionaries: `keys`, `values`, `mapValues`, `filterValues`, `merge(...)`, `deepMerge(base, override)` (non-empty arrays are replaced, an empty table never erases values)
- Arrays: `map`, `filter`, `reduce`, `find`, `contains`, `unique`, `reverse`, `chunk`, `groupBy`
- Random (optional `rng`): `shuffle`, `shuffleInPlace`, `sample`

## StateMachine

```lua
local machine = StateMachine.new({
	initial = "Idle",
	states = {
		Idle = { transitions = { "Run" }, onEnter = function(from, data) end, onExit = function(to, data) end },
		Run = { transitions = "*" }, -- "*" = any state
	},
})
```

| Member | Description |
| --- | --- |
| `:GetState()` / `:Is(state)` | |
| `:CanTransition(to)` / `:GetAllowedTransitions()` | |
| `:Start()` | Runs the initial state's `onEnter` once. |
| `:Transition(to, data?) -> boolean` | `false` if not allowed. Errors if called from inside a hook or listener (use `task.defer`). |
| `:OnChange(fn(from, to, data)) -> unsubscribe` | |

The config is validated on creation. If `onExit` errors the transition is cancelled; if `onEnter` or a
listener errors the state has already changed and the error is raised afterwards.
