--!strict
--[=[
	Retry: run a function that can fail (DataStore, HttpService, MarketplaceService...)
	and try again with exponential backoff and jitter.

	```lua
	local result = Retry.run(function(attempt)
		return dataStore:GetAsync(key)
	end, { attempts = 5, baseDelay = 1 })

	if result.ok then
		print("loaded", result.value, "after", result.attempts, "attempt(s)")
	else
		warn("gave up:", result.error)
	end
	```

	Delay before retry N = min(maxDelay, baseDelay * factor^(N-1)), then reduced
	randomly by up to `jitter` (0 = none, 1 = "full jitter") so many servers do not
	hammer a service at the same instant.

	`wait` and `rng` are injectable, so the logic is testable without real waiting.
]=]

export type Options = {
	--- Total number of tries, including the first one. Default 5.
	attempts: number?,
	--- Delay before the first retry, in seconds. Default 1.
	baseDelay: number?,
	--- Upper bound for any single delay. Default 30.
	maxDelay: number?,
	--- Growth per retry. Default 2.
	factor: number?,
	--- 0..1. How much of each delay may be randomly removed. Default 0.25.
	jitter: number?,
	--- Random source returning [0, 1). Default math.random.
	rng: (() -> number)?,
	--- Waiting function. Default task.wait.
	wait: ((seconds: number) -> ())?,
	--- Return false to stop retrying early (e.g. for a permanent error).
	shouldRetry: ((err: string, attempt: number) -> boolean)?,
	--- Called before each wait, handy for logging.
	onRetry: ((err: string, attempt: number, delay: number) -> ())?,
}

export type Result<T> = {
	ok: true,
	value: T,
	attempts: number,
} | {
	ok: false,
	error: string,
	attempts: number,
}

local Retry = {}

--- Pure helper: the delay (seconds) to wait after failed attempt number `attempt` (1-based).
function Retry.computeDelay(attempt: number, options: Options?, rng: (() -> number)?): number
	local opts: Options = options or {}
	local baseDelay = opts.baseDelay or 1
	local maxDelay = opts.maxDelay or 30
	local factor = opts.factor or 2
	local jitter = math.clamp(opts.jitter or 0.25, 0, 1)
	local random: () -> number = rng or opts.rng or function()
		return math.random()
	end

	local delay = math.min(maxDelay, baseDelay * factor ^ (attempt - 1))
	return delay * (1 - jitter * random())
end

function Retry.run<T>(fn: (attempt: number) -> T, options: Options?): Result<T>
	local opts: Options = options or {}
	local attempts = opts.attempts or 5
	assert(
		type(attempts) == "number" and attempts >= 1 and attempts % 1 == 0,
		"Retry: attempts must be an integer >= 1"
	)

	local wait: (seconds: number) -> () = opts.wait or function(seconds: number)
		task.wait(seconds)
	end
	local lastError = "unknown error"

	for attempt = 1, attempts do
		local ok, value = pcall(fn, attempt)
		if ok then
			return { ok = true, value = value :: T, attempts = attempt }
		end

		lastError = tostring(value)

		if attempt == attempts then
			break
		end
		if opts.shouldRetry and not opts.shouldRetry(lastError, attempt) then
			return { ok = false, error = lastError, attempts = attempt }
		end

		local delay = Retry.computeDelay(attempt, opts, nil)
		if opts.onRetry then
			opts.onRetry(lastError, attempt, delay)
		end
		wait(delay)
	end

	return { ok = false, error = lastError, attempts = attempts }
end

return Retry
