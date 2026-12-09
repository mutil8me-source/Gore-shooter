# Gore Shooter: prototype v0.1 (Godot 4.7.2, mobile web)

A 2D side-profile metroidvania-style shooter prototype, built for an Android phone browser (Chrome).

## Layout
- `project/`: Godot 4.7.2 project (Compatibility renderer). Open `project/project.godot`.
- `web/`: local web export (`index.html/.js/.wasm/.pck`), single-threaded (no COOP/COEP headers needed). Not committed: GitHub Actions builds it.
- `qa/webtest.mjs`: headless Chromium smoke test (Pixel 7 landscape emulation, multi-touch via CDP).
- `screenshot.png`: latest headless-Chromium capture.

## Rebuild
```
cd project
godot --headless --import
godot --headless --export-release "Web" ../web/index.html
```

## Controls
- Touch: left floating stick walks (push up to jump). Right floating stick aims 360°. The FIRE button sits in the bottom-right cluster. Hold it for auto-fire, or drag from it to aim while firing (one thumb). Every finger is tracked separately, so you can walk, aim and fire at the same time.
- Buttons: RESTART, FX HIGH/LOW (turns level-light shadows and the GPU blood mist on or off), AUTO-FIRE (fires when the aim stick is pushed past 85%), FULLSCREEN. The first tap also asks for fullscreen and a landscape lock.
- Keyboard/mouse: A/D or arrows walk, W/Space jump, mouse aims, left click or J fires, R restarts.

## URL debug flags
`?autotest` (bot walks and shoots enemies), `?status` (prints stats to the console every second), `?indoor` (start inside the building), `?zoom=2`, `?lowfx`, `?highfx` (turns off auto-quality), `?hd` (renders at the phone's full pixel ratio. The default caps it at 1.25 for speed), `?dark`.

## Code map (`project/scripts`)
| file | system |
|---|---|
| `skeleton_def.gd` | Body measurements from real human proportions (H = 1.78 m, 70 px/m): 16 segments with Mixamo-style names, joint offsets, joint limits, masses (Dempster), mapping to Mixamo bones |
| `gait.gd` | Gait curves that approximate motion-capture data (Winter's hip/knee/ankle curves, Catmull-Rom splines). Forward kinematics with feet planted on the ground, plus two-bone arm IK for holding the gun |
| `body_draw.gd` | Side-profile body outlines, layered damage drawing (clothes → skin → muscle → bone), bone shapes (skull, ribs/sternum, vertebrae, pelvis, femur, tibia/fibula, radius/ulna, foot) |
| `body_part.gd` | One RigidBody2D per segment (convex hull collision, light occluder, wounds, layer HP, entry/exit wound math) |
| `enemy.gd` | Enemy AI and walking (body parts frozen and animated while alive). On death: unfreeze, PinJoint2Ds at the joints, custom joint-angle limits, severing |
| `player.gd`, `player_rig.gd` | CharacterBody2D player, procedural walk, rifle, gun flashlight, muzzle flash, firing |
| `bullet.gd` | Ray-stepped physical bullets that take time to travel and drop slightly. They pass through body parts and lose speed each time |
| `blood.gd` | GPUParticles2D mist pool, CPU droplets that collide with the level and leave capped splat decals, bleeding wounds and stumps |
| `level.gd`, `sky.gd`, `flicker_light.gd`, `prop.gd` | Outdoor yard and indoor building, lights, one-sided occluders, physics crates |
| `hud.gd` | Multi-touch HUD and FPS counter |
| `game.gd` | Shared references, light textures, occluder helper |

## Hosting on GitHub Pages (built in CI)
The wasm is **not committed**. The Godot web template contains mbedTLS PEM marker strings (e.g. `-----BEGIN RSA PRIVATE KEY-----`). They are not keys, but secret scanners flag them. `.github/workflows/pages.yml` builds the game with Godot 4.7.2 on every push, runs `scripts/patch_wasm.sh` (replaces those dashes with `=`, same byte length) and deploys with GitHub Pages (Settings -> Pages -> Source: **GitHub Actions**).

- `main` branch -> https://mutil8me-source.github.io/Gore-shooter/
- `test` branch -> https://mutil8me-source.github.io/Gore-shooter/test/ (same site, built only if the branch exists; branch it from `main` so it has the workflow and `scripts/`)

Both builds are redeployed together on a push to either branch. You can also run the workflow by hand (Actions -> Run workflow).
