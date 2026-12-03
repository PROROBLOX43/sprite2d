-- LocalScript: an animated pixel-art sprite on a BillboardGui above a part, driven by a sprite sheet.
-- Sheet layout in this example: 8 columns of 32x32 frames.
--   row 1: idle (frames 1-4), run (frames 5-8)
--   row 2: the same frames mirrored (so flipOffset = 8)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Sprite2D = require(ReplicatedStorage:WaitForChild("Sprite2D"))

local SHEET = "rbxassetid://0" -- put your sprite sheet's asset id here

local anchor = workspace:WaitForChild("HeroAnchor") -- any part

local billboard = Instance.new("BillboardGui")
billboard.Size = UDim2.fromScale(4, 4) -- studs
billboard.AlwaysOnTop = false
billboard.LightInfluence = 0
billboard.Adornee = anchor
billboard.Parent = anchor

local image = Instance.new("ImageLabel")
image.Size = UDim2.fromScale(1, 1)
image.BackgroundTransparency = 1
image.Image = SHEET
image.Parent = billboard

local hero = Sprite2D.Animator.new(image, {
	frameSize = Vector2.new(32, 32),
	columns = 8,
	flipOffset = 8,
	clips = {
		idle = { frames = { 1, 2, 3, 4 }, fps = 6 },
		run = { frames = { 5, 6, 7, 8 }, fps = 12, events = { [2] = "footstep", [4] = "footstep" } },
	},
})

hero:onEvent("footstep", function()
	-- play a footstep sound here
end)

hero:play("idle")

-- Demo: run back and forth.
while true do
	hero:play("run")
	hero:setFlipped(false)
	task.wait(2)
	hero:setFlipped(true)
	task.wait(2)
	hero:play("idle")
	task.wait(1.5)
end
