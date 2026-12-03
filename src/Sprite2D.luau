--[[
	Sprite2D — a small toolkit for 2D, top-down and isometric games on Roblox.
	https://github.com/PROROBLOX43/sprite2d  ·  MIT License

	  Sprite2D.Camera    side / top-down / isometric camera with follow, dead zone, bounds and
	                     pixel snapping. Uses Roblox's new orthographic projection when it's
	                     available, and a near-orthographic fallback everywhere else.
	  Sprite2D.Animator  sprite-sheet animation on any ImageLabel (screen UI, SurfaceGui, BillboardGui):
	                     named clips, fps, looping, frame events, finished callbacks.
	  Sprite2D.Tilemap   builds a level from text rows ("####..##") and merges runs of the
	                     same tile into one part, so big maps stay cheap on phones.
	  Sprite2D.lockToPlane  keeps a character on a 2D plane for side-scrollers.

	Every function is documented below; the README has copy-paste examples.
]]

local RunService = game:GetService("RunService")

local Sprite2D = {}
Sprite2D.VERSION = "0.1.0"

---------------------------------------------------------------- shared update loop

local active: { [any]: boolean } = {}
local loop: RBXScriptConnection? = nil

local function track(obj: any)
	active[obj] = true
	if not loop then
		loop = RunService.Heartbeat:Connect(function(dt)
			for o in active do
				o:step(dt)
			end
		end)
	end
end

local function untrack(obj: any)
	active[obj] = nil
	if loop and next(active) == nil then
		loop:Disconnect()
		loop = nil
	end
end

---------------------------------------------------------------- maths helpers (pure, tested)

local Math = {}
Sprite2D.Math = Math

-- Pixel offset of frame `index` (1-based) in a sheet laid out left-to-right, top-to-bottom.
function Math.frameOffset(index: number, frameSize: Vector2, columns: number, spacing: Vector2?, margin: Vector2?): Vector2
	assert(index >= 1, "frame index starts at 1")
	local zeroBased = index - 1
	local col = zeroBased % columns
	local row = math.floor(zeroBased / columns)
	local gap = spacing or Vector2.zero
	local edge = margin or Vector2.zero
	return Vector2.new(edge.X + col * (frameSize.X + gap.X), edge.Y + row * (frameSize.Y + gap.Y))
end

-- Snap a number to a grid of 1/pixelsPerStud studs (keeps pixel art crisp while the camera moves).
function Math.snap(value: number, pixelsPerStud: number): number
	if not pixelsPerStud or pixelsPerStud <= 0 then
		return value
	end
	return math.round(value * pixelsPerStud) / pixelsPerStud
end

-- Distance a perspective camera with `fov` (degrees, vertical) must be from the plane
-- so that `viewHeight` studs fill the screen vertically.
function Math.distanceForHeight(viewHeight: number, fov: number): number
	return (viewHeight / 2) / math.tan(math.rad(fov) / 2)
end

-- Moves `current` toward `target` so `target` stays inside a dead zone of half-size `zone`.
function Math.deadZone(current: number, target: number, zone: number): number
	local delta = target - current
	if delta > zone then
		return target - zone
	elseif delta < -zone then
		return target + zone
	end
	return current
end

-- Frame-rate independent smoothing factor for lerp (0 = no movement, 1 = snap).
function Math.smoothAlpha(smoothing: number, dt: number): number
	if smoothing <= 0 then
		return 1
	end
	return 1 - math.exp(-dt / smoothing)
end

--[[
	Greedy horizontal run merge for tile grids.
	rows: array of strings, row 1 is the TOP of the map. Each character is a tile; "." and " " are empty.
	Returns an array of { char, row, col, width } — one entry per horizontal run of the same character.
	If mergeVertical is true, identical runs stacked on consecutive rows are merged into rectangles
	(entries then also carry `height`).
]]
function Math.mergeRuns(rows: { string }, mergeVertical: boolean?): { { char: string, row: number, col: number, width: number, height: number } }
	local runs = {}
	for r, line in rows do
		local c = 1
		local len = #line
		while c <= len do
			local ch = string.sub(line, c, c)
			if ch == "." or ch == " " then
				c += 1
			else
				local start = c
				while c + 1 <= len and string.sub(line, c + 1, c + 1) == ch do
					c += 1
				end
				table.insert(runs, { char = ch, row = r, col = start, width = c - start + 1, height = 1 })
				c += 1
			end
		end
	end
	if not mergeVertical then
		return runs
	end
	-- merge runs with the same char/col/width on consecutive rows
	local byKey: { [string]: any } = {}
	local merged = {}
	for _, run in runs do
		local key = `{run.char}|{run.col}|{run.width}`
		local above = byKey[key]
		if above and above.row + above.height == run.row then
			above.height += 1
		else
			table.insert(merged, run)
			byKey[key] = run
		end
	end
	return merged
end

---------------------------------------------------------------- Animator

export type Clip = {
	frames: { number },
	fps: number?,
	loop: boolean?,
	events: { [number]: string }?, -- frame index (position in `frames`) -> event name
}

export type AnimatorConfig = {
	frameSize: Vector2, -- pixel size of one frame
	columns: number, -- frames per row in the sheet
	clips: { [string]: Clip },
	spacing: Vector2?, -- pixels between frames
	margin: Vector2?, -- pixels before the first frame
	defaultFps: number?,
	autoUpdate: boolean?, -- default true; false = call :step(dt) yourself
	flipOffset: number?, -- if your sheet has mirrored frames, index offset to the mirrored copy
}

local Animator = {}
Animator.__index = Animator
Sprite2D.Animator = Animator

--[[
	Animator.new(imageLabel, config)
	imageLabel: any ImageLabel/ImageButton whose Image is the sprite sheet. ResampleMode is set to
	Pixelated so pixel art stays sharp.
]]
function Animator.new(label: any, config: AnimatorConfig)
	assert(label, "Animator.new needs an ImageLabel")
	assert(config and config.frameSize and config.columns and config.clips, "Animator.new needs frameSize, columns and clips")
	local self = setmetatable({
		Label = label,
		Config = config,
		Clip = nil :: string?,
		Playing = false,
		Flipped = false,
		Speed = 1,
		_index = 1,
		_time = 0,
		_eventHandlers = {} :: { [string]: { (string) -> () } },
		_finishedHandlers = {} :: { (string) -> () },
	}, Animator)
	pcall(function()
		label.ResampleMode = Enum.ResamplerMode.Pixelated
	end)
	label.ImageRectSize = config.frameSize
	if config.autoUpdate ~= false then
		track(self)
	end
	return self
end

function Animator:_apply()
	local clip = self.Config.clips[self.Clip]
	if not clip then
		return
	end
	local frame = clip.frames[self._index]
	if self.Flipped and self.Config.flipOffset then
		frame += self.Config.flipOffset
	end
	self.Label.ImageRectOffset = Math.frameOffset(frame, self.Config.frameSize, self.Config.columns, self.Config.spacing, self.Config.margin)
end

function Animator:_fire(eventName: string)
	local handlers = self._eventHandlers[eventName]
	if handlers then
		for _, fn in handlers do
			task.spawn(fn, eventName)
		end
	end
end

-- Play a clip. Playing the clip that's already playing does nothing unless restart is true.
function Animator:play(name: string, restart: boolean?)
	assert(self.Config.clips[name], `Animator: no clip called "{name}"`)
	if self.Clip == name and self.Playing and not restart then
		return
	end
	self.Clip = name
	self.Playing = true
	self._index = 1
	self._time = 0
	self:_apply()
	local clip = self.Config.clips[name]
	if clip.events and clip.events[1] then
		self:_fire(clip.events[1])
	end
end

function Animator:stop()
	self.Playing = false
end

-- Show frames from the mirrored part of the sheet (see config.flipOffset).
function Animator:setFlipped(flipped: boolean)
	if self.Flipped ~= flipped then
		self.Flipped = flipped
		self:_apply()
	end
end

-- Call fn(eventName) when a clip reaches a frame tagged with eventName (e.g. "footstep").
function Animator:onEvent(eventName: string, fn: (string) -> ())
	self._eventHandlers[eventName] = self._eventHandlers[eventName] or {}
	table.insert(self._eventHandlers[eventName], fn)
end

-- Call fn(clipName) when a non-looping clip finishes.
function Animator:onFinished(fn: (string) -> ())
	table.insert(self._finishedHandlers, fn)
end

function Animator:step(dt: number)
	if not self.Playing then
		return
	end
	local clip = self.Config.clips[self.Clip]
	local fps = (clip.fps or self.Config.defaultFps or 10) * self.Speed
	if fps <= 0 then
		return
	end
	self._time += dt
	local frameTime = 1 / fps
	local changed = false
	while self._time >= frameTime do
		self._time -= frameTime
		if self._index < #clip.frames then
			self._index += 1
		elseif clip.loop ~= false then
			self._index = 1
		else
			self.Playing = false
			self._time = 0
			for _, fn in self._finishedHandlers do
				task.spawn(fn, self.Clip)
			end
			break
		end
		changed = true
		if clip.events and clip.events[self._index] then
			self:_fire(clip.events[self._index])
		end
	end
	if changed then
		self:_apply()
	end
end

function Animator:destroy()
	untrack(self)
	self.Playing = false
end

---------------------------------------------------------------- Camera

export type CameraConfig = {
	mode: ("side" | "top" | "iso")?, -- default "side"
	viewHeight: number?, -- studs visible vertically (default 35, Roblox's ortho default)
	target: (BasePart | Model)?, -- what to follow
	smoothing: number?, -- seconds, 0 = locked (default 0.12)
	deadZone: Vector2?, -- studs the target can move before the camera follows (default 0,0)
	bounds: { min: Vector2, max: Vector2 }?, -- clamp camera centre (plane coordinates)
	pixelsPerStud: number?, -- snap camera to this pixel grid (pixel art); nil = off
	planeDepth: number?, -- side mode: Z of the play plane (default target's Z)
	isoYaw: number?, -- iso mode yaw in degrees (default 45)
	isoPitch: number?, -- iso mode pitch in degrees (default 35.264, true isometric)
	fallbackFov: number?, -- perspective fallback FOV (default 4; smaller = flatter)
	forceFallback: boolean?, -- don't use the orthographic projection even if available
}

local Camera2D = {}
Camera2D.__index = Camera2D
Sprite2D.Camera = Camera2D

local function targetPosition(target: any): Vector3?
	if not target or not target.Parent then
		return nil
	end
	if target:IsA("Model") then
		return target:GetPivot().Position
	end
	return target.Position
end

-- Tries to switch the camera to the engine's orthographic projection. Returns true on success.
function Camera2D.tryOrthographic(camera: Camera, viewHeight: number): boolean
	local ok = pcall(function()
		(camera :: any).ProjectionType = "Orthographic"
		;(camera :: any).OrthographicSize = viewHeight
	end)
	if ok then
		local okRead, value = pcall(function()
			return tostring((camera :: any).ProjectionType)
		end)
		return okRead and string.find(value, "Orthographic") ~= nil
	end
	return false
end

--[[
	Camera2D.new(config?) — call from a LocalScript. Takes over workspace.CurrentCamera.
	Returns an object with :setTarget(), :setViewHeight(), :shake(), :destroy().
]]
function Camera2D.new(config: CameraConfig?)
	assert(RunService:IsClient(), "Sprite2D.Camera must be created in a LocalScript")
	local cfg = config or {}
	local camera = workspace.CurrentCamera
	local self = setmetatable({
		Camera = camera,
		Config = cfg,
		Mode = cfg.mode or "side",
		ViewHeight = cfg.viewHeight or 35,
		Target = cfg.target,
		IsOrthographic = false,
		_center = nil :: Vector2?,
		_shake = 0,
		_shakeTime = 0,
	}, Camera2D)

	camera.CameraType = Enum.CameraType.Scriptable
	if not cfg.forceFallback then
		self.IsOrthographic = Camera2D.tryOrthographic(camera, self.ViewHeight)
	end
	if not self.IsOrthographic then
		camera.FieldOfView = cfg.fallbackFov or 4
	end
	track(self)
	return self
end

function Camera2D:setTarget(target: (BasePart | Model)?)
	self.Target = target
end

function Camera2D:setViewHeight(studs: number)
	self.ViewHeight = math.max(1, studs)
	if self.IsOrthographic then
		pcall(function()
			(self.Camera :: any).OrthographicSize = self.ViewHeight
		end)
	end
end

-- Screen shake: magnitude in studs, fades out over duration seconds.
function Camera2D:shake(magnitude: number, duration: number)
	self._shake = magnitude
	self._shakeTime = duration
	self._shakeTotal = duration
end

-- Plane coordinates: side = (X, Y), top/iso = (X, Z).
function Camera2D:_toPlane(p: Vector3): Vector2
	if self.Mode == "side" then
		return Vector2.new(p.X, p.Y)
	end
	return Vector2.new(p.X, p.Z)
end

function Camera2D:step(dt: number)
	local pos = targetPosition(self.Target)
	if not pos then
		return
	end
	local cfg = self.Config
	local goal = self:_toPlane(pos)
	local center = self._center or goal

	local zone = cfg.deadZone or Vector2.zero
	goal = Vector2.new(Math.deadZone(center.X, goal.X, zone.X), Math.deadZone(center.Y, goal.Y, zone.Y))
	local alpha = Math.smoothAlpha(cfg.smoothing or 0.12, dt)
	center = center:Lerp(goal, alpha)
	if cfg.bounds then
		center = Vector2.new(
			math.clamp(center.X, cfg.bounds.min.X, cfg.bounds.max.X),
			math.clamp(center.Y, cfg.bounds.min.Y, cfg.bounds.max.Y)
		)
	end
	self._center = center

	local view = center
	if self._shakeTime > 0 then
		self._shakeTime -= dt
		local strength = self._shake * math.max(0, self._shakeTime / (self._shakeTotal or 1))
		view += Vector2.new((math.random() * 2 - 1) * strength, (math.random() * 2 - 1) * strength)
	end
	if cfg.pixelsPerStud then
		view = Vector2.new(Math.snap(view.X, cfg.pixelsPerStud), Math.snap(view.Y, cfg.pixelsPerStud))
	end

	local distance = if self.IsOrthographic then 200 else Math.distanceForHeight(self.ViewHeight, self.Camera.FieldOfView)
	local cf
	if self.Mode == "side" then
		local depth = cfg.planeDepth or pos.Z
		local focus = Vector3.new(view.X, view.Y, depth)
		cf = CFrame.lookAt(focus + Vector3.new(0, 0, distance), focus)
	elseif self.Mode == "top" then
		local focus = Vector3.new(view.X, pos.Y, view.Y)
		cf = CFrame.lookAt(focus + Vector3.new(0, distance, 0), focus, Vector3.new(0, 0, -1))
	else -- iso
		local focus = Vector3.new(view.X, pos.Y, view.Y)
		local rot = CFrame.Angles(0, math.rad(cfg.isoYaw or 45), 0) * CFrame.Angles(-math.rad(cfg.isoPitch or 35.264), 0, 0)
		cf = CFrame.new(focus) * rot * CFrame.new(0, 0, distance)
	end
	self.Camera.CFrame = cf
	self.Camera.Focus = CFrame.new(cf.Position - cf.LookVector * distance)
end

function Camera2D:destroy()
	untrack(self)
	self.Camera.CameraType = Enum.CameraType.Custom
	if self.IsOrthographic then
		pcall(function()
			(self.Camera :: any).ProjectionType = "Perspective"
		end)
	end
	self.Camera.FieldOfView = 70
end

---------------------------------------------------------------- Tilemap

export type TileDef = {
	color: Color3?,
	material: Enum.Material?,
	template: BasePart?, -- cloned and resized instead of a plain Part
	canCollide: boolean?,
	transparency: number?,
	tag: string?, -- CollectionService tag added to the part (e.g. "Kill", "Ladder")
	solid: boolean?, -- false = skip creating parts (spawn markers etc.); positions still returned
}

export type TilemapConfig = {
	tileSize: number?, -- studs per tile (default 4)
	depth: number?, -- thickness in studs (default = tileSize)
	plane: ("side" | "top")?, -- side: rows go up in Y; top: rows go along Z (default "side")
	origin: Vector3?, -- world position of the top-left tile's corner
	mergeVertical: boolean?, -- also merge identical stacked runs (default true)
	parent: Instance?,
}

local Tilemap = {}
Sprite2D.Tilemap = Tilemap

--[[
	Tilemap.build(rows, tiles, config?) -> Model, markers
	rows:  { "##########", "#..P....E#", ... }  (row 1 is the top)
	tiles: { ["#"] = { color = Color3.fromRGB(90, 70, 50) }, P = { solid = false } }
	Characters not in `tiles` and "." / " " are empty.
	markers[char] is a list of world positions (tile centres) for every tile with that char —
	handy for spawn points, enemies and coins.
]]
function Tilemap.build(rows: { string }, tiles: { [string]: TileDef }, config: TilemapConfig?)
	local cfg = config or {}
	local size = cfg.tileSize or 4
	local depth = cfg.depth or size
	local plane = cfg.plane or "side"
	local origin = cfg.origin or Vector3.zero
	local model = Instance.new("Model")
	model.Name = "Tilemap"
	local markers: { [string]: { Vector3 } } = {}
	local CollectionService = game:GetService("CollectionService")

	local function worldCenter(row: number, col: number, width: number, height: number): Vector3
		local x = origin.X + (col - 1 + width / 2) * size
		local a = (row - 1 + height / 2) * size
		if plane == "side" then
			return Vector3.new(x, origin.Y - a, origin.Z)
		end
		return Vector3.new(x, origin.Y, origin.Z + a)
	end

	-- markers for every tile (before merging)
	for r, line in rows do
		for c = 1, #line do
			local ch = string.sub(line, c, c)
			if tiles[ch] then
				markers[ch] = markers[ch] or {}
				table.insert(markers[ch], worldCenter(r, c, 1, 1))
			end
		end
	end

	local count = 0
	for _, run in Math.mergeRuns(rows, cfg.mergeVertical ~= false) do
		local def = tiles[run.char]
		if def and def.solid ~= false then
			local part: BasePart
			if def.template then
				part = def.template:Clone()
			else
				part = Instance.new("Part")
				part.TopSurface = Enum.SurfaceType.Smooth
				part.BottomSurface = Enum.SurfaceType.Smooth
			end
			part.Anchored = true
			part.Name = `Tile_{run.char}`
			local w = run.width * size
			local h = run.height * size
			part.Size = if plane == "side" then Vector3.new(w, h, depth) else Vector3.new(w, depth, h)
			part.Position = worldCenter(run.row, run.col, run.width, run.height)
			if def.color then
				part.Color = def.color
			end
			if def.material then
				part.Material = def.material
			end
			if def.canCollide ~= nil then
				part.CanCollide = def.canCollide
			end
			if def.transparency then
				part.Transparency = def.transparency
			end
			if def.tag then
				CollectionService:AddTag(part, def.tag)
			end
			part.Parent = model
			count += 1
		end
	end
	model:SetAttribute("PartCount", count)
	model.Parent = cfg.parent or workspace
	return model, markers
end

-- Converts a world position to (row, col) for a map built with the same config.
function Tilemap.worldToTile(position: Vector3, config: TilemapConfig?): (number, number)
	local cfg = config or {}
	local size = cfg.tileSize or 4
	local origin = cfg.origin or Vector3.zero
	local col = math.floor((position.X - origin.X) / size) + 1
	local row
	if (cfg.plane or "side") == "side" then
		row = math.floor((origin.Y - position.Y) / size) + 1
	else
		row = math.floor((position.Z - origin.Z) / size) + 1
	end
	return row, col
end

---------------------------------------------------------------- side-scroller helper

--[[
	Sprite2D.lockToPlane(character, z?) -> disconnect function
	Keeps a character on the Z plane (side-scroller). Call on the client for the local player's
	character (it owns its physics) and optionally on the server for NPCs.
]]
function Sprite2D.lockToPlane(character: Model, z: number?): () -> ()
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	assert(root, "lockToPlane: character has no HumanoidRootPart")
	local depth = z or root.Position.Z
	local conn = RunService.Heartbeat:Connect(function()
		if not root.Parent then
			return
		end
		local p = root.Position
		if math.abs(p.Z - depth) > 0.01 then
			root.CFrame = root.CFrame + Vector3.new(0, 0, depth - p.Z)
		end
		local v = root.AssemblyLinearVelocity
		if v.Z ~= 0 then
			root.AssemblyLinearVelocity = Vector3.new(v.X, v.Y, 0)
		end
	end)
	return function()
		conn:Disconnect()
	end
end

return Sprite2D
