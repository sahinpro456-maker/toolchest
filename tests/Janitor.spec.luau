--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Janitor = require("../src/Janitor")

describe("Janitor", function()
	it("calls functions on cleanup", function()
		local janitor = Janitor.new()
		local called = false
		janitor:Add(function()
			called = true
		end)
		janitor:Cleanup()
		expect(called).toBe(true)
	end)

	it("returns the object that was added", function()
		local janitor = Janitor.new()
		local object = { Destroy = function() end }
		expect(janitor:Add(object)).toBe(object)
	end)

	it("cleans tables with Destroy / destroy / Disconnect / Cleanup", function()
		local janitor = Janitor.new()
		local hits = {}
		for _, name in { "Destroy", "destroy", "Disconnect", "Cleanup" } do
			janitor:Add({
				[name] = function()
					table.insert(hits, name)
				end,
			})
		end
		janitor:Cleanup()
		table.sort(hits)
		expect(hits).toEqual({ "Cleanup", "Destroy", "Disconnect", "destroy" })
	end)

	it("cleans in reverse order", function()
		local janitor = Janitor.new()
		local order = {}
		for i = 1, 3 do
			janitor:Add(function()
				table.insert(order, i)
			end)
		end
		janitor:Cleanup()
		expect(order).toEqual({ 3, 2, 1 })
	end)

	it("supports a custom method name", function()
		local janitor = Janitor.new()
		local closed = false
		janitor:Add({
			Close = function()
				closed = true
			end,
		}, "Close")
		janitor:Cleanup()
		expect(closed).toBe(true)
	end)

	it("cancels threads", function()
		local janitor = Janitor.new()
		local reached = false
		local thread = task.spawn(function()
			task.wait(0.05)
			reached = true
		end)
		janitor:Add(thread)
		janitor:Cleanup()
		task.wait(0.1)
		expect(reached).toBe(false)
	end)

	it("can be reused after Cleanup", function()
		local janitor = Janitor.new()
		local calls = 0
		janitor:Add(function()
			calls += 1
		end)
		janitor:Cleanup()
		janitor:Add(function()
			calls += 1
		end)
		janitor:Cleanup()
		janitor:Cleanup()
		expect(calls).toBe(2)
		expect(janitor:GetCount()).toBe(0)
	end)

	it("runs every task even if some error, then raises one combined error", function()
		local janitor = Janitor.new()
		local ran = {}
		janitor:Add(function()
			table.insert(ran, "a")
		end)
		janitor:Add(function()
			error("first failure")
		end)
		janitor:Add(function()
			error("second failure")
		end)
		janitor:Add(function()
			table.insert(ran, "d")
		end)
		local ok, err = pcall(function()
			janitor:Cleanup()
		end)
		expect(ok).toBe(false)
		expect(err).toContain("2 cleanup task(s) failed")
		expect(err).toContain("first failure")
		expect(err).toContain("second failure")
		expect(ran).toEqual({ "d", "a" })
		expect(janitor:GetCount()).toBe(0)
	end)

	it("Remove cleans one object and forgets it", function()
		local janitor = Janitor.new()
		local calls = 0
		local function task1()
			calls += 1
		end
		janitor:Add(task1)
		expect(janitor:Remove(task1)).toBe(true)
		expect(janitor:Remove(task1)).toBe(false)
		janitor:Cleanup()
		expect(calls).toBe(1)
	end)

	it("replaces tasks that share a key", function()
		local janitor = Janitor.new()
		local log = {}
		janitor:Add(function()
			table.insert(log, "old")
		end, nil, "slot")
		janitor:Add(function()
			table.insert(log, "new")
		end, nil, "slot")
		expect(log).toEqual({ "old" })
		expect(janitor:GetCount()).toBe(1)
		janitor:Cleanup()
		expect(log).toEqual({ "old", "new" })
	end)

	it("Get and RemoveKey work with keys", function()
		local janitor = Janitor.new()
		local called = false
		local fn = function()
			called = true
		end
		janitor:Add(fn, nil, "k")
		expect(janitor:Get("k")).toBe(fn)
		expect(janitor:RemoveKey("k")).toBe(true)
		expect(called).toBe(true)
		expect(janitor:Get("k")).toBeNil()
		expect(janitor:RemoveKey("k")).toBe(false)
	end)

	it("cleans objects added after Destroy immediately", function()
		local janitor = Janitor.new()
		janitor:Destroy()
		local called = false
		janitor:Add(function()
			called = true
		end)
		expect(called).toBe(true)
		expect(janitor:IsDestroyed()).toBe(true)
		expect(janitor:GetCount()).toBe(0)
	end)

	it("rejects things it cannot clean up", function()
		local janitor = Janitor.new()
		expect(function()
			janitor:Add(42)
		end).toThrow("don't know how to clean up")
		expect(function()
			janitor:Add({})
		end).toThrow("don't know how to clean up")
		expect(function()
			janitor:Add({}, "Missing")
		end).toThrow("no method 'Missing'")
	end)

	it("tasks may add new tasks while cleaning", function()
		local janitor = Janitor.new()
		local calls = 0
		janitor:Add(function()
			janitor:Add(function()
				calls += 1
			end)
		end)
		janitor:Cleanup()
		expect(calls).toBe(0)
		janitor:Cleanup()
		expect(calls).toBe(1)
	end)

	describe("Roblox object kinds (simulated)", function()
		local function fakeConnection()
			local connection = { __rbxType = "RBXScriptConnection", Connected = true }
			function connection:Disconnect()
				self.Connected = false
			end
			return connection
		end

		it("disconnects RBXScriptConnections", function()
			local janitor = Janitor.new()
			local connection = janitor:Add(fakeConnection())
			expect(connection.Connected).toBe(true)
			janitor:Cleanup()
			expect(connection.Connected).toBe(false)
		end)

		it("destroys Instances", function()
			local janitor = Janitor.new()
			local destroyed = false
			janitor:Add({
				__rbxType = "Instance",
				Destroy = function()
					destroyed = true
				end,
			})
			janitor:Cleanup()
			expect(destroyed).toBe(true)
		end)

		it("LinkToInstance destroys the janitor when the instance is destroyed", function()
			local handlers = {}
			local connection = fakeConnection()
			local instance = {
				__rbxType = "Instance",
				Destroying = {
					Connect = function(_, handler)
						table.insert(handlers, handler)
						return connection
					end,
				},
				Destroy = function() end,
			}

			local janitor = Janitor.new()
			local cleaned = false
			janitor:Add(function()
				cleaned = true
			end)
			janitor:LinkToInstance(instance)

			expect(janitor:IsDestroyed()).toBe(false)
			handlers[1]() -- the instance is destroyed
			expect(janitor:IsDestroyed()).toBe(true)
			expect(cleaned).toBe(true)
			expect(connection.Connected).toBe(false) -- the link itself was disconnected
		end)

		it("LinkToInstance disconnects when the janitor is cleaned first", function()
			local connection = fakeConnection()
			local instance = {
				__rbxType = "Instance",
				Destroying = {
					Connect = function()
						return connection
					end,
				},
			}
			local janitor = Janitor.new()
			janitor:LinkToInstance(instance)
			janitor:Destroy()
			expect(connection.Connected).toBe(false)
		end)
	end)
end)
