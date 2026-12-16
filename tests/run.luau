--!nocheck
-- Run all specs:  lune run tests/run
local fs = require("@lune/fs")

-- Roblox provides `task` as a global; Lune exposes it as a module. Bridge the gap so
-- the library code can run unchanged in tests.
getfenv(0).task = require("@lune/task")

local Framework = require("./framework")

local names = {}
for _, entry in fs.readDir("tests") do
	local name = string.match(entry, "^(.+%.spec)%.luau$")
	if name then
		table.insert(names, name)
	end
end
table.sort(names)

for _, name in names do
	require("./" .. name)
end

Framework.run()
