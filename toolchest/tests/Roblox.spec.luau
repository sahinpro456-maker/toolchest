--!nocheck
-- Code paths that touch real Roblox datatypes. Lune ships Instance, Vector3, CFrame...
-- so these run without Studio.
local roblox = require("@lune/roblox")
local T = require("./framework")
local describe, it, expect = T.describe, T.it, T.expect
local Janitor = require("../src/Janitor")
local Validate = require("../src/Validate")
local V = Validate

describe("Janitor with real Instances", function()
	it("destroys added Instances", function()
		local folder = roblox.Instance.new("Folder")
		local janitor = Janitor.new()
		local part = janitor:Add(roblox.Instance.new("Part"))
		part.Parent = folder
		expect(#folder:GetChildren()).toBe(1)
		janitor:Cleanup()
		expect(#folder:GetChildren()).toBe(0)
	end)

	it("Remove destroys a single Instance", function()
		local folder = roblox.Instance.new("Folder")
		local janitor = Janitor.new()
		local a = janitor:Add(roblox.Instance.new("Part"))
		local b = janitor:Add(roblox.Instance.new("Part"))
		a.Parent = folder
		b.Parent = folder
		expect(janitor:Remove(a)).toBe(true)
		expect(#folder:GetChildren()).toBe(1)
		janitor:Destroy()
		expect(#folder:GetChildren()).toBe(0)
	end)

	it("destroys an Instance added after the janitor was destroyed", function()
		local folder = roblox.Instance.new("Folder")
		local janitor = Janitor.new()
		janitor:Destroy()
		local part = roblox.Instance.new("Part")
		part.Parent = folder
		janitor:Add(part)
		expect(#folder:GetChildren()).toBe(0)
	end)
end)

describe("Validate with Roblox datatypes", function()
	local function check(checker, value)
		return (checker(value))
	end

	it("vector3 accepts finite vectors and rejects NaN / infinity", function()
		local checker = V.vector3()
		expect(check(checker, roblox.Vector3.new(1, 2, 3))).toBe(true)
		expect(check(checker, roblox.Vector3.new(0 / 0, 0, 0))).toBe(false)
		expect(check(checker, roblox.Vector3.new(0, math.huge, 0))).toBe(false)
		expect(check(checker, roblox.Vector3.new(0, 0, -math.huge))).toBe(false)
		local _, err = checker("nope")
		expect(err).toContain("expected Vector3")
	end)

	it("vector3 enforces a maximum length", function()
		local checker = V.vector3(10)
		expect(check(checker, roblox.Vector3.new(6, 8, 0))).toBe(true) -- length exactly 10
		local ok, err = checker(roblox.Vector3.new(11, 0, 0))
		expect(ok).toBe(false)
		expect(err).toContain("too large")
	end)

	it("cframe accepts finite CFrames and rejects NaN / infinity", function()
		local checker = V.cframe()
		expect(check(checker, roblox.CFrame.new(1, 2, 3))).toBe(true)
		expect(check(checker, roblox.CFrame.new(0 / 0, 0, 0))).toBe(false)
		expect(check(checker, roblox.CFrame.new(0, math.huge, 0))).toBe(false)
		expect(check(checker, roblox.Vector3.new(1, 1, 1))).toBe(false)
	end)

	it("cframe enforces a maximum distance from the origin", function()
		local checker = V.cframe(100)
		expect(check(checker, roblox.CFrame.new(60, 80, 0))).toBe(true)
		local ok, err = checker(roblox.CFrame.new(0, 500, 0))
		expect(ok).toBe(false)
		expect(err).toContain("too far")
	end)

	it("typeOf and instance work with real values", function()
		expect(check(V.typeOf("Vector3"), roblox.Vector3.new())).toBe(true)
		expect(check(V.typeOf("CFrame"), roblox.Vector3.new())).toBe(false)

		local part = roblox.Instance.new("Part")
		expect(check(V.instance(), part)).toBe(true)
		expect(check(V.instance("BasePart"), part)).toBe(true)
		expect(check(V.instance("Folder"), part)).toBe(false)
		expect(check(V.instance(), {})).toBe(false)
	end)

	it("works inside object schemas", function()
		local move = V.object({
			target = V.vector3(500),
			speed = V.number(0, 50),
		})
		expect(check(move, { target = roblox.Vector3.new(10, 0, 10), speed = 16 })).toBe(true)
		local ok, err = move({ target = roblox.Vector3.new(0 / 0, 0, 0), speed = 16 })
		expect(ok).toBe(false)
		expect(err).toContain("value.target")
	end)
end)
