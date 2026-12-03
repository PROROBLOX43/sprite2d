--[[
	Sprite2D tests. Put the Sprite2D ModuleScript in ReplicatedStorage and run this from the
	Studio command bar (or a Script). Prints "Sprite2D: N passed, 0 failed".
]]

local Sprite2D = require(game:GetService("ReplicatedStorage"):WaitForChild("Sprite2D"))
local M = Sprite2D.Math

local passed, failed = 0, 0
local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		warn("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function near(a: number, b: number, eps: number?)
	assert(math.abs(a - b) < (eps or 1e-4), `expected {b}, got {a}`)
end

test("frameOffset grid", function()
	local size = Vector2.new(32, 32)
	assert(M.frameOffset(1, size, 4) == Vector2.new(0, 0))
	assert(M.frameOffset(4, size, 4) == Vector2.new(96, 0))
	assert(M.frameOffset(5, size, 4) == Vector2.new(0, 32))
	assert(M.frameOffset(6, size, 4, Vector2.new(2, 2), Vector2.new(1, 1)) == Vector2.new(1 + 34, 1 + 34))
end)

test("snap", function()
	near(M.snap(1.26, 8), 1.25)
	near(M.snap(-0.07, 16), -0.0625)
	near(M.snap(3.3333, 0), 3.3333)
end)

test("distanceForHeight", function()
	-- 90 degree FOV: half height == distance
	near(M.distanceForHeight(20, 90), 10)
end)

test("deadZone", function()
	near(M.deadZone(0, 1, 2), 0)
	near(M.deadZone(0, 5, 2), 3)
	near(M.deadZone(0, -5, 2), -3)
end)

test("smoothAlpha", function()
	near(M.smoothAlpha(0, 1 / 60), 1)
	local a = M.smoothAlpha(0.1, 1 / 60)
	assert(a > 0 and a < 1)
	-- two half steps == one full step (frame-rate independence)
	local half = M.smoothAlpha(0.1, 1 / 120)
	near(1 - (1 - half) ^ 2, a)
end)

test("mergeRuns horizontal", function()
	local runs = M.mergeRuns({ "##..###", "#.##..#" }, false)
	assert(#runs == 5, `got {#runs}`)
	assert(runs[1].width == 2 and runs[2].col == 5 and runs[2].width == 3)
end)

test("mergeRuns vertical", function()
	local runs = M.mergeRuns({ "##.#", "##.#", "##..", "#..." }, true)
	-- "##" x3 rows -> 1 rect, "#" col4 x2 -> 1 rect, "#" row4 -> 1
	assert(#runs == 3, `got {#runs}`)
	local big = runs[1]
	assert(big.width == 2 and big.height == 3)
end)

test("mergeRuns different chars", function()
	local runs = M.mergeRuns({ "##^^##" })
	assert(#runs == 3)
	assert(runs[2].char == "^" and runs[2].width == 2)
end)

test("animator plays, loops and fires events", function()
	local label = Instance.new("ImageLabel")
	local anim = Sprite2D.Animator.new(label, {
		frameSize = Vector2.new(16, 16),
		columns = 4,
		autoUpdate = false,
		clips = {
			run = { frames = { 1, 2, 3, 4 }, fps = 10, events = { [3] = "step" } },
			jump = { frames = { 5, 6 }, fps = 10, loop = false },
		},
	})
	local steps = 0
	anim:onEvent("step", function()
		steps += 1
	end)
	anim:play("run")
	assert(label.ImageRectOffset == Vector2.new(0, 0))
	assert(label.ImageRectSize == Vector2.new(16, 16))
	anim:step(0.1)
	assert(label.ImageRectOffset == Vector2.new(16, 0))
	anim:step(0.2) -- frames 3, 4
	assert(label.ImageRectOffset == Vector2.new(48, 0))
	anim:step(0.1) -- loops to 1
	assert(label.ImageRectOffset == Vector2.new(0, 0))
	task.wait() -- event handlers run in task.spawn
	assert(steps == 1, `steps {steps}`)

	local finished = nil
	anim:onFinished(function(name)
		finished = name
	end)
	anim:play("jump")
	assert(label.ImageRectOffset == Vector2.new(0, 16))
	anim:step(0.35)
	assert(anim.Playing == false)
	assert(label.ImageRectOffset == Vector2.new(16, 16), "stays on last frame")
	task.wait()
	assert(finished == "jump")
	anim:destroy()
	label:Destroy()
end)

test("animator flip offset and restart rules", function()
	local label = Instance.new("ImageLabel")
	local anim = Sprite2D.Animator.new(label, {
		frameSize = Vector2.new(10, 10),
		columns = 8,
		flipOffset = 8,
		autoUpdate = false,
		clips = { idle = { frames = { 1, 2 } } },
	})
	anim:play("idle")
	anim:setFlipped(true)
	assert(label.ImageRectOffset == Vector2.new(0, 10), "mirrored frame is one row down")
	anim:step(0.1)
	anim:play("idle") -- same clip, no restart
	assert(label.ImageRectOffset == Vector2.new(10, 10))
	anim:play("idle", true)
	assert(label.ImageRectOffset == Vector2.new(0, 10))
	anim:destroy()
	label:Destroy()
end)

test("tilemap builds merged parts and markers", function()
	local folder = Instance.new("Folder")
	folder.Name = "Sprite2DTest"
	folder.Parent = workspace
	local model, markers = Sprite2D.Tilemap.build({
		"########",
		"#..P..C#",
		"########",
	}, {
		["#"] = { color = Color3.new(0.4, 0.3, 0.2) },
		P = { solid = false },
		C = { solid = false },
	}, { tileSize = 4, parent = folder, origin = Vector3.new(0, 12, 0) })
	-- top row, bottom row (merged with nothing: middle row differs), two side walls
	local parts = model:GetChildren()
	assert(#parts == 4, `got {#parts} parts`)
	assert(model:GetAttribute("PartCount") == 4)
	local p = markers.P[1]
	assert(p == Vector3.new(4 * 3 + 2, 12 - 4 - 2, 0), tostring(p))
	local row, col = Sprite2D.Tilemap.worldToTile(p, { tileSize = 4, origin = Vector3.new(0, 12, 0) })
	assert(row == 2 and col == 4, `{row},{col}`)
	folder:Destroy()
end)

print(`Sprite2D: {passed} passed, {failed} failed`)
return failed
