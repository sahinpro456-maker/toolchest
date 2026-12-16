--!nocheck
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local StateMachine = require("../src/StateMachine")

local function simple(log)
	log = log or {}
	local function hooks(name)
		return {
			onEnter = function(from, data)
				table.insert(log, `enter {name} from {from} ({data})`)
			end,
			onExit = function(to, data)
				table.insert(log, `exit {name} to {to} ({data})`)
			end,
		}
	end
	local idle = hooks("Idle")
	idle.transitions = { "Walking", "Jumping" }
	local walking = hooks("Walking")
	walking.transitions = { "Idle", "Jumping" }
	local jumping = hooks("Jumping")
	jumping.transitions = { "Idle" }
	return StateMachine.new({
		initial = "Idle",
		states = { Idle = idle, Walking = walking, Jumping = jumping, Dead = {} },
	}),
		log
end

describe("StateMachine", function()
	it("starts in the initial state", function()
		local machine = simple()
		expect(machine:GetState()).toBe("Idle")
		expect(machine:Is("Idle")).toBe(true)
		expect(machine:Is("Walking")).toBe(false)
	end)

	it("allows listed transitions and refuses the rest", function()
		local machine = simple()
		expect(machine:CanTransition("Walking")).toBe(true)
		expect(machine:CanTransition("Dead")).toBe(false)
		expect(machine:CanTransition("Nope")).toBe(false)
		expect(machine:Transition("Dead")).toBe(false)
		expect(machine:Transition("Nope")).toBe(false)
		expect(machine:GetState()).toBe("Idle")
		expect(machine:Transition("Walking")).toBe(true)
		expect(machine:GetState()).toBe("Walking")
	end)

	it("treats a state without transitions as a dead end", function()
		local machine = StateMachine.new({ initial = "A", states = { A = { transitions = { "B" } }, B = {} } })
		expect(machine:Transition("B")).toBe(true)
		expect(machine:Transition("A")).toBe(false)
		expect(machine:GetAllowedTransitions()).toEqual({})
	end)

	it("lists allowed transitions without exposing internals", function()
		local machine = simple()
		local allowed = machine:GetAllowedTransitions()
		expect(allowed).toEqual({ "Walking", "Jumping" })
		table.insert(allowed, "Hacked")
		expect(machine:GetAllowedTransitions()).toEqual({ "Walking", "Jumping" })
	end)

	it("runs onExit, then onEnter, with the data", function()
		local machine, log = simple()
		machine:Transition("Walking", "d1")
		machine:Transition("Idle", "d2")
		expect(log).toEqual({
			"exit Idle to Walking (d1)",
			"enter Walking from Idle (d1)",
			"exit Walking to Idle (d2)",
			"enter Idle from Walking (d2)",
		})
	end)

	it("Start runs the initial onEnter exactly once", function()
		local machine, log = simple()
		machine:Start()
		machine:Start()
		expect(log).toEqual({ "enter Idle from nil (nil)" })
	end)

	it("a transition marks the machine as started", function()
		local machine, log = simple()
		machine:Transition("Walking")
		machine:Start() -- must not run Walking's onEnter a second time
		expect(#log).toBe(2)
	end)

	it("the wildcard allows any state", function()
		local machine = StateMachine.new({
			initial = "A",
			states = { A = { transitions = "*" }, B = {}, C = {} },
		})
		expect(machine:GetAllowedTransitions()).toEqual({ "A", "B", "C" })
		expect(machine:Transition("C")).toBe(true) -- reachable from A through the wildcard
		expect(machine:Transition("A")).toBe(false) -- but C itself is a dead end
	end)

	it("allows a self transition only when it is listed", function()
		local entered = 0
		local machine = StateMachine.new({
			initial = "A",
			states = {
				A = {
					transitions = { "A" },
					onEnter = function()
						entered += 1
					end,
				},
			},
		})
		expect(machine:Transition("A")).toBe(true)
		expect(entered).toBe(1)
		local strict = StateMachine.new({ initial = "A", states = { A = { transitions = {} } } })
		expect(strict:Transition("A")).toBe(false)
	end)

	it("notifies listeners and supports unsubscribing", function()
		local machine = simple()
		local seen = {}
		local unsubscribe = machine:OnChange(function(from, to, data)
			table.insert(seen, `{from}>{to}:{data}`)
		end)
		machine:Transition("Walking", 1)
		unsubscribe()
		machine:Transition("Idle", 2)
		expect(seen).toEqual({ "Idle>Walking:1" })
	end)

	it("lets a listener unsubscribe itself while being notified", function()
		local machine = simple()
		local calls = 0
		local unsubscribe
		unsubscribe = machine:OnChange(function()
			calls += 1
			unsubscribe()
		end)
		machine:OnChange(function()
			calls += 10
		end)
		machine:Transition("Walking")
		machine:Transition("Idle")
		expect(calls).toBe(21)
	end)

	it("validates the configuration up front", function()
		expect(function()
			StateMachine.new({ initial = "Missing", states = { A = {} } })
		end).toThrow("initial state 'Missing'")
		expect(function()
			StateMachine.new({ initial = "A", states = { A = { transitions = { "Typo" } } } })
		end).toThrow("unknown transition target 'Typo'")
	end)

	it("raises an error for a transition made from inside a hook", function()
		local machine
		machine = StateMachine.new({
			initial = "A",
			states = {
				A = {
					transitions = { "B", "C" },
					onExit = function()
						machine:Transition("C")
					end,
				},
				B = {},
				C = {},
			},
		})
		expect(function()
			machine:Transition("B")
		end).toThrow("inside a hook")
		expect(machine:GetState()).toBe("A") -- onExit failed, so nothing changed
		-- and the machine is usable again afterwards
		expect(function()
			machine:CanTransition("B")
		end).toNotThrow()
	end)

	it("cancels the transition when onExit errors", function()
		local machine = StateMachine.new({
			initial = "A",
			states = {
				A = {
					transitions = { "B" },
					onExit = function()
						error("cannot leave")
					end,
				},
				B = {},
			},
		})
		expect(function()
			machine:Transition("B")
		end).toThrow("cannot leave")
		expect(machine:GetState()).toBe("A")
	end)

	it("keeps the new state and still notifies when onEnter errors", function()
		local notified = false
		local machine = StateMachine.new({
			initial = "A",
			states = {
				A = { transitions = { "B" } },
				B = {
					transitions = { "A" },
					onEnter = function()
						error("enter failed")
					end,
				},
			},
		})
		machine:OnChange(function()
			notified = true
		end)
		expect(function()
			machine:Transition("B")
		end).toThrow("enter failed")
		expect(machine:GetState()).toBe("B")
		expect(notified).toBe(true)
		-- not stuck in a busy state: the next transition works normally
		expect(machine:Transition("A")).toBe(true)
		expect(machine:GetState()).toBe("A")
	end)
end)
