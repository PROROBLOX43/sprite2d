-- Script in ServerScriptService: builds a small side-scroller level from text.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Sprite2D = require(ReplicatedStorage:WaitForChild("Sprite2D"))

local LEVEL = {
	"##########################################",
	"#........................................#",
	"#..............CCC.................C.....#",
	"#.............#####...........#######....#",
	"#....CC..................................#",
	"#...####.........^^^.........CC..........#",
	"#P..............######......####.......E.#",
	"##########################################",
}

local level, markers = Sprite2D.Tilemap.build(LEVEL, {
	["#"] = { color = Color3.fromRGB(86, 66, 52), material = Enum.Material.Slate },
	["^"] = { color = Color3.fromRGB(200, 40, 40), tag = "Kill", canCollide = false },
	C = { solid = false }, -- coin spawn points
	P = { solid = false }, -- player spawn
	E = { solid = false }, -- exit
}, {
	tileSize = 4,
	origin = Vector3.new(0, 40, 0),
})
print(`Level built with {level:GetAttribute("PartCount")} parts`)

-- Player spawn
local spawn = Instance.new("SpawnLocation")
spawn.Size = Vector3.new(4, 1, 4)
spawn.Anchored = true
spawn.CanCollide = false
spawn.Transparency = 1
spawn.Position = markers.P[1]
spawn.Parent = level

-- Coins
for _, position in markers.C do
	local coin = Instance.new("Part")
	coin.Shape = Enum.PartType.Cylinder
	coin.Size = Vector3.new(0.4, 2, 2)
	coin.Color = Color3.fromRGB(255, 200, 40)
	coin.Material = Enum.Material.Neon
	coin.Anchored = true
	coin.CanCollide = false
	coin.CFrame = CFrame.new(position) * CFrame.Angles(0, math.rad(90), 0)
	coin.Parent = level
	coin.Touched:Connect(function(hit)
		if hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid") then
			coin:Destroy()
		end
	end)
end

-- Spikes
for _, part in level:GetChildren() do
	if part:HasTag("Kill") then
		part.Touched:Connect(function(hit)
			local humanoid = hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.Health = 0
			end
		end)
	end
end
