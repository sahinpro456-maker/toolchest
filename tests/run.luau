--!nocheck
-- Run all specs:  lune run tests/run
local fs = require("@lune/fs")

-- Roblox provides `task` as a global; Lune exposes it as a module. Bridge the gap so
-- the library code can run unchanged in tests.
getfenv(0).task = require("@lune/task")

-- Lune has no RBXScriptConnection, so tests tag plain tables with `__rbxType` and `typeof`
-- reports that tag. This lets Janitor's connection / Instance paths run for real.
local realTypeof = typeof
getfenv(0).typeof = function(value)
	if realTypeof(value) == "table" then
		local tag = rawget(value, "__rbxType")
		if tag then
			return tag
		end
	end
	return realTypeof(value)
end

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
