# Sprite2D

**Make 2D, top-down and isometric games on Roblox: a camera, sprite-sheet animation and text-to-level tilemaps in one ModuleScript.**

Roblox just added an [orthographic camera](https://devforum.roblox.com/t/studio-beta-build-2d-isometric-and-top-down-games-with-orthographic-camera/4966772) (Studio beta) and is pushing 2D games as first-class. Sprite2D gives you the rest of a 2D game kit, and it **works in published games today**: when the real orthographic projection isn't available, it falls back to a near-orthographic camera that looks almost identical.

```lua
local Sprite2D = require(ReplicatedStorage.Sprite2D)

-- Camera: side-scroller following the player
Sprite2D.Camera.new({ mode = "side", target = character.HumanoidRootPart, viewHeight = 40 })

-- Level from text
Sprite2D.Tilemap.build({
	"##########",
	"#P....C..#",
	"##########",
}, { ["#"] = { color = Color3.fromRGB(86, 66, 52) }, P = { solid = false }, C = { solid = false } })

-- Sprite-sheet animation on any ImageLabel
local hero = Sprite2D.Animator.new(imageLabel, {
	frameSize = Vector2.new(32, 32), columns = 8,
	clips = { idle = { frames = {1,2,3,4}, fps = 6 }, run = { frames = {5,6,7,8}, fps = 12 } },
})
hero:play("run")
```

## Features

**Camera** (`Sprite2D.Camera`)
- Modes: `side` (platformers), `top` (top-down RPGs, strategy), `iso` (true isometric, adjustable yaw/pitch)
- Uses Roblox's `Orthographic` projection automatically when available; otherwise a narrow-FOV camera that looks near-orthographic (`camera.IsOrthographic` tells you which)
- Smooth, frame-rate independent follow, dead zone, level bounds, screen shake
- **Pixel snapping** (`pixelsPerStud`) so pixel art doesn't shimmer while the camera moves

**Animator** (`Sprite2D.Animator`)
- Named clips with fps and looping, `play` / `stop` / speed control
- Frame events (`events = { [2] = "footstep" }`) and finished callbacks
- Mirrored sprites via `flipOffset` (point it at the mirrored copy in your sheet)
- Works on screen UI, `SurfaceGui` and `BillboardGui`; sets pixelated resampling for crisp pixel art
- All animators share **one** Heartbeat connection

**Tilemap** (`Sprite2D.Tilemap`)
- Build levels from text rows; each character is a tile type (color, material, template part, tag, collision)
- **Merges runs of the same tile into single parts** (horizontally and vertically). The example platformer level has 125 solid tiles but builds as **10 parts**, which matters on phones
- Non-solid tiles become **markers**: spawn points, coins, enemies, exits
- `side` (rows go up in Y) or `top` (rows go along Z) layouts, plus `worldToTile` for grid logic

**`Sprite2D.lockToPlane(character, z)`**: keeps a character on the 2D plane for side-scrollers.

## Install

Create a **ModuleScript** named `Sprite2D` in `ReplicatedStorage` and paste in [`src/Sprite2D.luau`](src/Sprite2D.luau).

## Examples

| File | What it shows |
|---|---|
| [`examples/Platformer.server.luau`](examples/Platformer.server.luau) | Level from text, spawn point, coins and spikes from markers |
| [`examples/Platformer.client.luau`](examples/Platformer.client.luau) | Side camera with dead zone, bounds and landing shake, plus plane lock |
| [`examples/HeroSprite.client.luau`](examples/HeroSprite.client.luau) | Animated pixel-art sprite on a BillboardGui with flipping and footstep events |

## API

### Camera

```lua
local cam = Sprite2D.Camera.new({
	mode = "side",            -- "side" | "top" | "iso"
	target = part or model,
	viewHeight = 35,          -- studs visible vertically
	smoothing = 0.12,         -- seconds; 0 = locked to target
	deadZone = Vector2.new(4, 3),
	bounds = { min = Vector2.new(0, 0), max = Vector2.new(200, 50) }, -- side: X/Y, top/iso: X/Z
	pixelsPerStud = 8,        -- pixel snapping (optional)
	planeDepth = 0,           -- side mode: Z of the play plane
	isoYaw = 45, isoPitch = 35.264,
	fallbackFov = 4,          -- used when orthographic isn't available
	forceFallback = false,
})
cam:setTarget(part)  cam:setViewHeight(50)  cam:shake(0.5, 0.3)  cam:destroy()
```

### Animator

```lua
local a = Sprite2D.Animator.new(imageLabel, {
	frameSize = Vector2.new(32, 32), columns = 8,
	spacing = Vector2.new(0, 0), margin = Vector2.new(0, 0),
	flipOffset = 8,      -- optional
	defaultFps = 10,
	autoUpdate = true,   -- false = call a:step(dt) yourself
	clips = { name = { frames = {1, 2, 3}, fps = 10, loop = true, events = { [2] = "hit" } } },
})
a:play("name", restart?)  a:stop()  a:setFlipped(true)  a.Speed = 1.5
a:onEvent("hit", fn)  a:onFinished(fn)  a:destroy()
```

### Tilemap

```lua
local model, markers = Sprite2D.Tilemap.build(rows, tiles, {
	tileSize = 4, depth = 4, plane = "side", origin = Vector3.new(0, 40, 0),
	mergeVertical = true, parent = workspace,
})
-- tiles[char] = { color?, material?, template?, canCollide?, transparency?, tag?, solid? }
-- markers[char] = { Vector3, ... } tile centres
local row, col = Sprite2D.Tilemap.worldToTile(position, sameConfig)
```

### Math helpers

`Sprite2D.Math.frameOffset`, `snap`, `distanceForHeight`, `deadZone`, `smoothAlpha`, `mergeRuns`. Pure functions, handy on their own.

## Notes on the orthographic beta

As of the beta, orthographic projection works **in Studio only** and the API may change; sun shadows and some reflections aren't correct yet ([announcement](https://devforum.roblox.com/t/studio-beta-build-2d-isometric-and-top-down-games-with-orthographic-camera/4966772)). Sprite2D detects support at runtime, so when Roblox ships it to live games your game switches over with no code changes.

## Tests

Put Sprite2D in `ReplicatedStorage` and run [`tests/Sprite2D.spec.luau`](tests/Sprite2D.spec.luau) from the command bar.

## License

MIT © QuartzGamesStudios
