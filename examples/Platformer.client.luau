-- LocalScript in StarterPlayer > StarterCharacterScripts: side-scroller camera + 2D movement.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Sprite2D = require(ReplicatedStorage:WaitForChild("Sprite2D"))

local character = script.Parent
local root = character:WaitForChild("HumanoidRootPart")

-- Keep the player on the level's plane (the level is built at Z = 0).
local unlock = Sprite2D.lockToPlane(character, 0)

local camera = Sprite2D.Camera.new({
	mode = "side",
	target = root,
	viewHeight = 40, -- studs visible top to bottom
	smoothing = 0.1,
	deadZone = Vector2.new(4, 3),
	bounds = { min = Vector2.new(30, 12), max = Vector2.new(140, 30) },
	planeDepth = 0,
})
print(camera.IsOrthographic and "Using orthographic camera" or "Using near-orthographic fallback camera")

-- Shake the camera when the player lands hard.
local humanoid = character:WaitForChild("Humanoid")
humanoid.StateChanged:Connect(function(_, new)
	if new == Enum.HumanoidStateType.Landed and root.AssemblyLinearVelocity.Y < -60 then
		camera:shake(0.6, 0.25)
	end
end)

humanoid.Died:Connect(function()
	unlock()
	camera:destroy()
end)
