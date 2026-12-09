# Gore Shooter: prototype v0.1 (Godot 4.7.2, mobile web)

A 2D side-profile metroidvania-style shooter prototype, built for an Android phone browser (Chrome).

## Layout
- `project/`: Godot 4.7.2 project (Compatibility renderer). Open `project/project.godot`.
- `web/`: local web export (`index.html/.js/.wasm/.pck`), single-threaded (no COOP/COEP headers needed). Not committed: GitHub Actions builds it.
- `qa/`: headless tests and screenshots.
- `mocap/`: offline motion-capture tools.
- `screenshot.png`: latest headless-Chromium capture.

## Rebuild
```
cd project
godot --headless --import
godot --headless --export-release "Web" ../web/index.html
```

## Controls
- **Left stick** (bottom-left, floating): left/right walks, the stick direction aims 360°. It never jumps. **Double-tap and hold** the second tap to run.
- **Tap-to-aim**: touch anywhere else (outside the buttons) to aim at your finger and fire; hold to keep firing, drag and the aim follows. A tap overrides the stick aim while it is held.
- **FIRE** and **JUMP** buttons on the far right. Each has a dead zone (1.2x its radius) that never counts as a tap-aim, so pressing FIRE does not move the aim.
- Every finger is tracked by its own touch index. Mouse events that browsers synthesise after touches are ignored.
- Top buttons: RESTART, FX HIGH/LOW, FULLSCREEN.
- Keyboard/mouse: A/D walk, Shift run, W/Space jump, mouse aims, left click or J fires, R restarts.

## URL debug flags
`?autotest` (bot), `?status` (stats and input events in the console), `?indoor`, `?zoom=2`, `?lowfx`, `?highfx`, `?dark`,
`?hd` (full device pixel ratio; by default the game renders at min(DPR, 1.25) x 0.85, i.e. ~15% fewer pixels per axis, and the browser upscales),
`?lab=tnt|channel|bone|shatter|sever|entrails|brain|heart|controls` (one stationary enemy, the player fires at a chosen spot; dice can be forced with `?channel=1`, `?shatter=1`, `?spill=1`, `?lat=0.3`; `?slowmo=0.2` slows time after the shot).

## Physics numbers
- **Bullet**: 5.56x45 mm NATO M855, 4.0 g at 910 m/s (M4 carbine), E = 1656 J, 63,700 px/s at 70 px/m. Momentum the bullet loses inside a body, m x (v_in - v_out), is applied to that body (`IMPACT_GAIN = 1`, i.e. real). A crate stops it and takes its full momentum. Player recoil is the real 0.045 m/s.
- **Body**: 80.7 kg (mean adult body mass, North America; Walpole et al. 2012, BMC Public Health 12:439), split with de Leva (1996) segment fractions: head 5.60 kg, upper trunk 12.88, middle trunk 13.18, lower trunk 9.01, upper arm 2.19, forearm 1.31, hand 0.49, thigh 11.43, shank 3.49, foot 1.11 kg (sum 80.7). Each rigid body's origin is its centroid (centre of mass).
- **Tissue**: velocity decays as exp(-path / 0.45 m) in soft tissue, exp(-path / 1.2 m) in lung. Bone absorbs a fixed energy (skull 120 J, ribs 50, spine 120-150, pelvis 200, femur 300, tibia 220, humerus 180, forearm 120, hand 50, foot 60) and deflects the bullet up to +-0.6 x absorbed/energy rad; below 120 m/s the bullet lodges.
- **Third axis**: each bullet path gets a random lateral position, and each bone/organ has a lateral band (spine ~12% of chest shots, heart left of centre, lungs either side, long bones the middle third of a limb).
- **Tuned, documented**: living hit flinch = damped springs kicked by the real angular impulse (x4 on trunk/head for the startle reflex), 0.6 m/s reflexive step back; on death a 0.7 m/s shove on the upper body so the corpse falls back a bit. Damage = 0.03 x joules deposited x body-region multiplier.

## Gore model
- **Wounds** are local: 50% of exiting bullets leave a through-and-through (small entry hole, bigger ragged exit), 50% tear a channel along the path. A lodged bullet leaves only an entry hole. Wound polygons are built once per hit and clipped to the silhouette.
- **Bone** breaks where it is hit (25% shatter into more, bigger fragments; pooled RigidBody2D fragments, 36 max). Limb bones split the segment at the break: the distal piece becomes its own body with proportional mass on a floppy hinge (broken bone). A broken spine, pelvis or leg bone drops the enemy.
- **Dismemberment**: when a torn channel crosses a break, flesh is gone all the way across and the piece is severed (no joint): it falls, flops and can still be shot. Neck = decapitation. Stumps show muscle and a jagged bone end. Max 24 loose pieces (oldest removed).
- **Head**: the brain is behind the skull, reached only where the skull gives way; brain matter (pinkish grey) sprays out of the exit along the bullet and oozes from both holes.
- **Chest**: heart and lungs sit behind the ribs. Heart hits bleed heavily with fast pulsing arterial spurts (~145 bpm) while the heart beats; collapse after 0.6-1.5 s. Lung hits leak frothy, brighter blood.
- **Abdomen**: guts behind the abdominal wall; a hit can spill an intestine, a verlet rope that pays out of the wound and piles on the floor (max 4 ropes, 2 per enemy).
- **Blood budget**: `Blood.SCALE = 0.7` cuts every blood budget by 30% (drop/decal/bleeder caps, GPU particle amount, spray counts, bleed rates), including brain, heart and lung effects.

## Motion capture
Running, the running jump and both landings are real motion capture from the **CMU Graphics Lab Motion Capture Database** (mocap.cs.cmu.edu, free to use), BVH conversion by Bruce Hahne, via the una-dinosauria/cmu-mocap GitHub mirror: run = subject 35 trial 22, leap = 49_04, run > jump > stop = 75_03. `mocap/` holds the offline tools (BVH parse, forward kinematics, projection onto the side view, retarget to `SkeletonDef`, hip-height solve so feet land on the floor) that generate `project/scripts/mocap_data.gd`. Arms stay on IK to hold the rifle; walking still uses the Winter gait curves.

## Code map (`project/scripts`)
| file | system |
|---|---|
| `skeleton_def.gd` | Segments, joints, limits, de Leva mass fractions, 80.7 kg body |
| `pose.gd` | Walk curves (Winter), mocap clip sampling and cross-fades, hit-reaction offsets, FK, two-bone arm IK, grounding |
| `mocap_data.gd` | Generated mocap clips (see above) |
| `anatomy.gd` | Bones and organs per segment, lateral bands, tissue constants, path tracing |
| `body_draw.gd` | Silhouettes, clothing details, wound shape helpers |
| `body_part.gd` | One RigidBody2D per segment or piece: ballistics through anatomy, wounds, fractures, splitting |
| `enemy.gd` | AI, walking, flinch springs, death, joints and limits, fractures, amputation |
| `gore.gd` | Pooled bone fragments, intestine ropes, loose-piece cap |
| `bullet.gd` | Real-ballistics ray-stepped bullet |
| `blood.gd` | Blood, brain matter, frothy blood, heart-driven pulsing bleeders, decals |
| `player.gd`, `player_rig.gd` | Player, walk/run/leap/land state machine, rifle, lights |
| `hud.gd` | Touch controls |
| `main.gd`, `game.gd`, `level.gd`, `sky.gd`, `flicker_light.gd`, `prop.gd` | Scene, QA lab, shared helpers, level |

## Tests
- `qa/check.sh`: compile check.
- `node qa/webtest.mjs '?status&controls' out.png`: tap-fire, FIRE keeps the aim, JUMP, double-tap run and the running leap (exits 1 on failure).
- `SHOTS=1000,2000 node qa/webtest.mjs '?lab=brain&zoom=5&slowmo=0.2' out.png`: screenshot series. Round 2 pictures are in `qa/round2/`.

## Hosting on GitHub Pages (built in CI)
The wasm is **not committed**. The Godot web template contains mbedTLS PEM marker strings (e.g. `-----BEGIN RSA PRIVATE KEY-----`). They are not keys, but secret scanners flag them. `.github/workflows/pages.yml` builds the game with Godot 4.7.2 on every push, runs `scripts/patch_wasm.sh` (replaces those dashes with `=`, same byte length) and deploys with GitHub Pages (Settings -> Pages -> Source: **GitHub Actions**).

- `main` branch -> https://mutil8me-source.github.io/Gore-shooter/
- `test` branch -> https://mutil8me-source.github.io/Gore-shooter/test/ (same site, built only if the branch exists; branch it from `main` so it has the workflow and `scripts/`)

Both builds are redeployed together on a push to either branch. You can also run the workflow by hand (Actions -> Run workflow).
