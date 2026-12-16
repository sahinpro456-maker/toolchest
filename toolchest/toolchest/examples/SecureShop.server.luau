--!nonstrict
--[[
	Example: a server-side "buy item" remote that is safe against exploiters.

	Put this in ServerScriptService. Expects:
	- ReplicatedStorage.Packages.Toolchest (this library)
	- ReplicatedStorage.BuyItem (a RemoteEvent)

	What it shows:
	- Validate  : the payload is checked before anything uses it
	- RateLimiter: spam is dropped, and the limiter forgets players who leave
	- Janitor   : per-player cleanup in one place
	- Retry     : saving to a DataStore with backoff
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Toolchest = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("Toolchest") :: any) :: any
local Janitor, RateLimiter, Retry, Validate =
	Toolchest.Janitor, Toolchest.RateLimiter, Toolchest.Retry, Toolchest.Validate

local PRICES = { sword = 100, shield = 80 }

local buyRemote = ReplicatedStorage:WaitForChild("BuyItem") :: RemoteEvent
local store = DataStoreService:GetDataStore("ShopExample")

-- Only the shape of the request is described here; the server still decides prices.
local buyRequest = Validate.object({
	itemId = Validate.literal("sword", "shield"),
	quantity = Validate.integer(1, 10),
})

local limiter = RateLimiter.new({ capacity = 5, refillPerSecond = 1 })

local coins: { [Player]: number } = {}
local janitors: { [Player]: any } = {}

local function save(player: Player)
	local amount = coins[player]
	if amount == nil then
		return
	end
	local result = Retry.run(function()
		store:SetAsync(tostring(player.UserId), { coins = amount })
	end, { attempts = 5, baseDelay = 1 })
	if not result.ok then
		warn(`Could not save {player.Name} after {result.attempts} attempts: {result.error}`)
	end
end

Players.PlayerAdded:Connect(function(player)
	coins[player] = 500
	local janitor = Janitor.new()
	janitors[player] = janitor
	janitor:Add(function()
		save(player)
		coins[player] = nil
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	limiter:Remove(player) -- otherwise the Player object is kept in memory
	local janitor = janitors[player]
	if janitor then
		janitors[player] = nil
		janitor:Destroy()
	end
end)

buyRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
	if not limiter:Consume(player) then
		return -- too many requests: ignore silently, an exploiter learns nothing
	end

	local ok, err = buyRequest(payload)
	if not ok then
		warn(`{player.Name} sent an invalid purchase: {err}`)
		return
	end

	local request = payload :: { itemId: string, quantity: number }
	local total = PRICES[request.itemId] * request.quantity
	local balance = coins[player]
	if balance == nil or balance < total then
		return
	end
	coins[player] = balance - total
	-- give the item here
end)
