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
- **FIRE** and **JUMP** buttons on the far right, **GRAB** above JUMP. Each has a dead zone (1.2x its radius) that never counts as a tap-aim, so pressing FIRE does not move the aim.
- **JUMP again in the air**: tucked somersault. Let go and the flip carries on until you are upright; hold it and you keep flipping. Touch down mid-flip and you roll until upright, then stand.
- **GRAB** (hold): picks up the nearest loose thing, grabs a ledge in front (climbs up) or a ceiling / beam / hanging lamp above (hangs on a hinge: swing with the stick or your momentum, aim and fire one-handed). Let go = drop / let go. **Drag** the GRAB finger and let go = throw it the opposite way (slingshot; longer drag = harder). JUMP while hanging = somersault off. You can flip into a grab.
- Every finger is tracked by its own touch index. Mouse events that browsers synthesise after touches are ignored.
- Top buttons: RESTART, FULLSCREEN.
- Keyboard/mouse: A/D walk, Shift run, W/Space jump, G grab (hold), mouse aims, left click or J fires, R restarts.

## URL debug flags
`?autotest` (bot), `?status` (stats and input events in the console), `?indoor`, `?zoom=2`,
`?hd` (full device pixel ratio; by default the game renders at min(DPR, 1.25) x 0.85, i.e. ~15% fewer pixels per axis, and the browser upscales),
`?lab=tnt|channel|bone|shatter|sever|entrails|brain|heart|helmet|pierce|controls|one` (one stationary enemy, the player fires at a chosen spot; dice can be forced with `?channel=1`, `?shatter=1`, `?spill=1`, `?lat=0.3`; `?slowmo=0.2` slows time after the shot), `?helmet=1|0`, `?pierce=1|0`, `?knock=1|0`, `?split=1|0` (force those dice),
`?at=x,y` (start position), `?noenemies`, `?qa=<scenario>` (scripted move tests, see Tests; add `&hold` to keep running), `?bench=N` (N extra idle enemies), `?dumplevel`.

## Physics numbers
- **Bullet**: 5.56x45 mm NATO M855, 4.0 g at 910 m/s (M4 carbine), E = 1656 J, 63,700 px/s at 70 px/m. Momentum the bullet loses inside a body, m x (v_in - v_out), is applied to that body (`IMPACT_GAIN = 1`, i.e. real). Wood lets it through (see Armour, furniture). Player recoil is the real 0.045 m/s.
- **Body**: 80.7 kg (mean adult body mass, North America; Walpole et al. 2012, BMC Public Health 12:439), split with de Leva (1996) segment fractions: head 5.60 kg, upper trunk 12.88, middle trunk 13.18, lower trunk 9.01, upper arm 2.19, forearm 1.31, hand 0.49, thigh 11.43, shank 3.49, foot 1.11 kg (sum 80.7). Each rigid body's origin is its centroid (centre of mass).
- **Tissue**: velocity decays as exp(-path / 0.45 m) in soft tissue, exp(-path / 1.2 m) in lung. Bone absorbs a fixed energy (skull 120 J, ribs 50, spine 120-150, pelvis 200, femur 300, tibia 220, humerus 180, forearm 120, hand 50, foot 60) and deflects the bullet up to +-0.6 x absorbed/energy rad; below 120 m/s the bullet lodges.
- **Third axis**: each bullet path gets a random lateral position, and each bone/organ has a lateral band (spine ~12% of chest shots, heart left of centre, lungs either side, long bones the middle third of a limb).
- **Tuned, documented**: living hit flinch = damped springs kicked by the real angular impulse (x4 on trunk/head for the startle reflex), 0.6 m/s reflexive step back; on death a 0.7 m/s shove on the upper body so the corpse falls back a bit. Damage = 0.03 x joules deposited x body-region multiplier.

## Armour, furniture, carrying
- **Helmets** (half the enemies): ACH-style aramid shell, 1.45 kg. Real helmets are rated for handgun rounds and fragments, not 5.56 rifle fire; per the design brief they are treated as highly resistant: 25% of hits pierce (losing 60% of their energy) and go on into the skull and brain, the rest stop in the shell or glance off (keeping 20% of their energy). A stopped or glancing hit knocks the helmet off 60% of the time, with the bullet's real momentum (it becomes a loose, grabbable 1.45 kg body).
- **Wood** (`wood.gd`): tables (22 kg), chairs (6.5 kg), shelves (28 kg), crates (12 kg) are rigid bodies made of planks, each with a grain direction. Wood fails along the grain like the bone model: a shot passes through (~3% energy per cm), snaps thin members across the grain and splits wide boards lengthwise 35% of the time; an impact over 28 kg m/s from a moving body (thrown object, flying corpse) or a > 9 m/s hit against the level breaks it too. Every plank becomes its own piece (jagged ends, a long sliver), and pieces can break again while big enough.
- **Grabbing** (`grab.gd`): one rule for every loose body (group `grabbable`, or a corpse / severed piece) within reach; it only looks at the connected mass. Under 6 kg: held in the free hand on a pin joint, rifle stays in the trigger hand (you can fire). A ragdoll of 6 kg or more: fireman's carry, hips pinned to the shoulder, the rest drapes with physics. Anything else of 6 kg or more: carried in both hands. Both of these sling the rifle (no firing) and slow you down. Throws are limited by human throwing work, 200 J at full draw: v = sqrt(2E/m), max 18 m/s, so a 5 kg head leaves at ~9 m/s and an 80.7 kg body at ~2.2 m/s (about a metre). Thrown things hit enemies with their momentum (flinch, damage, knocked down above 70 kg m/s) and smash furniture.

## Gore model
- **Wounds** are local: 65% of exiting bullets leave a through-and-through (small entry hole, bigger ragged exit), 35% tear a channel along the path. A lodged bullet leaves only an entry hole. Wound polygons are built once per hit and clipped to the silhouette.
- **Bone** breaks where it is hit (25% shatter into more, bigger fragments; pooled RigidBody2D fragments, 36 max). Limb bones split the segment at the break: the distal piece becomes its own body with proportional mass on a floppy hinge (broken bone). A broken spine, pelvis or leg bone drops the enemy.
- **Dismemberment**: when a torn channel crosses a break, flesh is gone all the way across and the piece is severed (no joint): it falls, flops and can still be shot. Neck = decapitation. Stumps show muscle and a jagged bone end. Max 24 loose pieces (oldest removed).
- **Head**: the brain is behind the skull, reached only where the skull gives way; brain matter (pinkish grey) sprays out of the exit along the bullet and oozes from both holes.
- **Chest**: heart and lungs sit behind the ribs. Heart hits bleed heavily with fast pulsing arterial spurts (~145 bpm) while the heart beats; collapse after 0.6-1.5 s. Lung hits leak frothy, brighter blood.
- **Abdomen**: guts behind the abdominal wall; a hit can spill an intestine, a verlet rope that pays out of the wound and piles on the floor (max 4 ropes, 2 per enemy).
- **Inner layers are lazy**: an undamaged segment owns no damage data at all (`BodyPart.dmg` is null) and draws only its surface; the record of wounds, fractures, torn channels and exposed tissue is created by the first hit. Bone and organ tables are shared per segment kind.
- **Blood budget**: `Blood.SCALE = 0.7` cuts every blood budget by 30% (drop/decal/bleeder caps, GPU particle amount, spray counts, bleed rates), including brain, heart and lung effects.

## Motion capture
Running, the running jump and both landings are real motion capture from the **CMU Graphics Lab Motion Capture Database** (mocap.cs.cmu.edu, free to use), BVH conversion by Bruce Hahne, via the una-dinosauria/cmu-mocap GitHub mirror: run = subject 35 trial 22, leap = 49_04, run > jump > stop = 75_03. `mocap/` holds the offline tools (BVH parse, forward kinematics, projection onto the side view, retarget to `SkeletonDef`, hip-height solve so feet land on the floor) that generate `project/scripts/mocap_data.gd`. Arms stay on IK to hold the rifle; walking still uses the Winter gait curves.

Round 3 adds body-relative clips (`mocap/make_rel.py`; the clip gives the body SHAPE relative to the hips, the game supplies the whole-body rotation): **TUCK** = 88_01 frames 48-84 (tucked phase of a standing back tuck; CMU has no front tuck, so the front flip uses this tuck shape with a procedural forward spin), **ROLL** = 127_23 frames 96-232 (forward shoulder roll and stand-up), **CLIMB** = 01_12 frames 1940-2120 (playground climb onto a ledge; root path procedural), **HANG** = 43_02 frames 330-615 (swinging from a bar; indexed by the swing angle of the physical pendulum).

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
| `player.gd`, `player_rig.gd` | Player, walk/run/leap/land/flip/roll/climb/hang state machine, rifle (in hand or slung) |
| `grab.gd` | Generic grab / carry / throw by mass |
| `armor.gd`, `chunk.gd` | Helmet ballistics, loose rigid chunks (knocked-off helmets) |
| `wood.gd` | Breakable wooden furniture and pieces |
| `tex.gd` | Procedural textures (brick, rusty metal, concrete, steel beam) |
| `qa_driver.gd` | Scripted QA scenarios (`?qa=`) |
| `hud.gd` | Touch controls |
| `main.gd`, `game.gd`, `level.gd`, `sky.gd` | Scene, QA lab, shared helpers, level |

## Level
9560 x 3600 px (137 x 51 m), 4.0x the round-2 area; 353 m of walkable surface (round 2: 91 m). Yard -> brick building with mezzanine and catwalk -> alley with a container -> three-storey warehouse with steel beams -> ten-storey tower. Storeys are linked by 2 m blocks you jump and climb; every rise is at most 3.3 m (jump + ledge grab). 22 enemies (half with helmets), 50 pieces of furniture. Enemies more than 500 px outside the view stop thinking and animating, and settled off-screen corpses are frozen until seen again.

**No lighting engine** (since round 3b): no flashlight, lamps, moonlight, shadows or darkness; everything is drawn unlit at the same full brightness. Lamp fixtures stay as decoration and hanging lamps can still be grabbed. The lit version is kept as git tag `lighting-r3`.

## Tests
- `qa/check.sh`: compile check.
- `node qa/webtest.mjs '?status&controls' out.png`: tap-fire, FIRE keeps the aim, JUMP, double-tap run and the running leap (exits 1 on failure).
- `SHOTS=1000,2000 node qa/webtest.mjs '?lab=brain&zoom=5&slowmo=0.2' out.png`: screenshot series (`SYNC=regex` counts from a log line). Round 2 pictures are in `qa/round2/`, round 3 in `qa/round3/` (`qa/round3_shots.sh`).
- `qa/moves.sh`: round-3 suite, native and headless. Flip to upright, hold = keep flipping, landing mid-flip rolls, ledge climb, hang + swing + one-handed fire, flip into a grab and out of it, two-handed carry + throw that breaks furniture, shooting furniture, the GRAB button dead zone + multi-touch, corpse fireman's carry (weak throw) + one-handed helmet, helmet stop/knock-off and pierce labs, and `qa/passable.py` (no impassable obstacles: every walkable surface reachable from the spawn and back).

## Hosting on GitHub Pages (built in CI)
The wasm is **not committed**. The Godot web template contains mbedTLS PEM marker strings (e.g. `-----BEGIN RSA PRIVATE KEY-----`). They are not keys, but secret scanners flag them. `.github/workflows/pages.yml` builds the game with Godot 4.7.2 on every push, runs `scripts/patch_wasm.sh` (replaces those dashes with `=`, same byte length) and deploys with GitHub Pages (Settings -> Pages -> Source: **GitHub Actions**).

- `main` branch -> https://mutil8me-source.github.io/Gore-shooter/
- `test` branch -> https://mutil8me-source.github.io/Gore-shooter/test/ (same site, built only if the branch exists; branch it from `main` so it has the workflow and `scripts/`)

Both builds are redeployed together on a push to either branch. You can also run the workflow by hand (Actions -> Run workflow).
