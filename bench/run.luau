--!nocheck
-- Micro-benchmarks for maintainers:  lune run bench/run
-- Numbers come from Lune, not Roblox: use them to compare versions and to spot
-- accidental O(n^2) behaviour, not as absolute figures.
getfenv(0).task = require("@lune/task")

local Signal = require("../src/Signal")
local TableUtil = require("../src/TableUtil")
local RateLimiter = require("../src/RateLimiter")

local function time(label, fn)
	local start = os.clock()
	fn()
	print(string.format("%-52s %8.1f ms", label, (os.clock() - start) * 1000))
end

for _, n in { 5000, 20000 } do
	time(`Signal: connect {n}, disconnect oldest first`, function()
		local signal = Signal.new()
		local connections = {}
		for i = 1, n do
			connections[i] = signal:Connect(function() end)
		end
		for i = 1, n do
			connections[i]:Disconnect()
		end
	end)

	time(`Signal: connect {n}, disconnect newest first`, function()
		local signal = Signal.new()
		local connections = {}
		for i = 1, n do
			connections[i] = signal:Connect(function() end)
		end
		for i = n, 1, -1 do
			connections[i]:Disconnect()
		end
	end)
end

time("Signal: 1 listener, 200000 fires", function()
	local signal = Signal.new()
	local count = 0
	signal:Connect(function()
		count += 1
	end)
	for _ = 1, 200000 do
		signal:Fire()
	end
end)

time("Signal: 1000 listeners, 200 fires", function()
	local signal = Signal.new()
	for _ = 1, 1000 do
		signal:Connect(function() end)
	end
	for _ = 1, 200 do
		signal:Fire()
	end
end)

time("RateLimiter: 500000 Consume calls on 1000 keys", function()
	local limiter = RateLimiter.new({ capacity = 10, refillPerSecond = 5 })
	for i = 1, 500000 do
		limiter:Consume(i % 1000)
	end
end)

time("TableUtil.deepCopy: 2000 x (100-key nested table)", function()
	local sample = {}
	for i = 1, 100 do
		sample["k" .. i] = { a = i, b = { c = i }, d = { 1, 2, 3 } }
	end
	for _ = 1, 2000 do
		TableUtil.deepCopy(sample)
	end
end)
