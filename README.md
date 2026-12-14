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
- **FIRE** and **JUMP** buttons on the far right, **GRAB** above JUMP, **PUNCH** above FIRE and **KICK** left of PUNCH (the cluster is arranged in an arc for the right thumb). Each has a dead zone (1.2x its radius) that never counts as a tap-aim, so pressing a button does not move the aim, and every button works while the stick is held (multi-touch).
- **PUNCH** / **KICK** (round 4b): they work standing, walking, **running** and **jumping**, and **KICK also while hanging** from a fixture (one hand on the bar, the rifle hand free; the foot kicks, hits push things and the swing is pushed back by the reaction). Standing: both legs come from the mocap kick, the support foot stays planted. Moving / in the air / hanging: only the kicking leg (and a little trunk) comes from the clip, the other leg keeps running, flying or hanging, so it becomes a running or flying kick that blends back into the stride and the landing; a running kick or punch does not slow you. Not in a somersault, roll or ledge climb (tucked / both hands busy); no punch while hanging or carrying.
- **PUNCH** / **KICK**: motion-capture melee (see Motion capture). Hits push and hurt living enemies (flinch / knock-down), shove corpses and loose things, and a kick breaks wooden furniture. Punch only with free hands; kick any time (even carrying a body). No firing during a strike.
- **JUMP again in the air**: tucked somersault. Let go and the flip carries on until you are upright; hold it and you keep flipping. Touch down mid-flip and you roll until upright, then stand.
- **GRAB** (hold): picks up the nearest loose thing, grabs a ledge in front (climbs up) or a ceiling / beam / hanging lamp above (hangs on a hinge: swing with the stick or your momentum, aim and fire one-handed). Let go = drop / let go. **Drag** the GRAB finger and let go = throw it the opposite way (slingshot; longer drag = harder). JUMP while hanging = somersault off. You can flip into a grab.
- Every finger is tracked by its own touch index. Mouse events that browsers synthesise after touches are ignored.
- Top right: RESTART, FULLSCREEN. Top left: always-on readout `fps  frame-ms  kills` and the room name.
- **Doors** (round 7): side doors at floor level and at gallery / balcony height (3.3 m) at either end of a room: walk into one. **Back doors** in the back wall: stand in front and push the stick **up** (or E) for 0.2 s. The screen fades and the linked room loads.
- **Weapons** (round 7): **< NAME ammo >** arrows at the top centre switch weapons (keyboard Q / Tab). FIRE fires the gun (rifle full-auto, handgun and shotgun one shot per press), swings a melee weapon, or draws the bow: **drag the FIRE finger** to aim opposite the drag (like a GRAB throw; longer drag = fuller draw) and let go to shoot; a FIRE hold without a drag draws to full in 0.6 s at the stick aim. Reloads are automatic when the magazine is empty.
- **CROUCH** (round 7): a toggle button between the stick zone and the button cluster (keyboard C). It is a layer on every ground move: walking (slower, no running), firing, punching, kicking, carrying. Behind furniture it hides you, and enemies stop advancing when you are hidden.
- Keyboard/mouse: A/D walk, Shift run, W/Space jump, G grab (hold), F punch, V kick, mouse aims, left click or J fires, R restarts.

## Round 8 systems

- **Fists on the grips.** `Armory.GRIPS` gives every weapon a near and far grip (place along the weapon, offset, fist angle). Both hands close into fists (`BodyDraw` "fist") on the pistol grip and fore-end, on melee handles, and on both hands for two-handed weapons. This holds through swings, recoil, the shotgun pump and reloads, where the off hand goes to the magazine. The weapon follows the near fist after IK. QA `grips`: near 0 px, far up to 2 px. The axe bit now faces forward and leads the swing (QA `axe`). Enemies hold their weapons the same way.
- **Crouch.** Leg IK with the feet raised under the pelvis. The trunk stays nearly upright, and weight shifts onto the lead foot with the trail heel up; crouch-walk keeps the gait. The crouched capsule is sized to the folded body. There is a headroom check before standing, so you stay crouched under a low ceiling (QA `crouchwall`). Furniture is still background (you pass in front of it). Walls, ceilings and fixtures collide.
- **Hanging things.** Cut from 39 to 8 (Garage, Workshop and Attic chains, a meat hook, gym rings and punch bag, the lobby plant, the library lantern). GRAB catches a chain, rope or ring in reach, and you swing as a pendulum about its ceiling mount. The chain stays taut to the hand, its length is held exactly, and the stick pumps the swing. Let go and the chain swings on (QA `chaingrab`, `dangles`).
- **Enemy AI** (`ai.gd` EnemyAI plus the moves in `enemy.gd`):
  - **Thinking.** A state machine runs at 10 Hz, with each man's timing staggered.
  - **Senses.** Vision cone with a line-of-sight ray (your cover exposure shortens their range). They hear gunshots and know where a hit came from.
  - **States.** PATROL, INVESTIGATE, CHASE, FIGHT, SHOOT, COVER (wounded or reloading: crouch behind a fixture or furniture, pop up to fire), FLEE (badly hurt; cornered, he fights), PICKUP (unarmed men fetch dropped weapons).
  - **Moves.** Same mocap and procedural layers as the player: walk, run (RUN clip), jump, hop low obstacles, tucked front flip, ledge and furniture climb (CLIMB clip, hands on the edge), stairs, crouch, punch and kick (CMU 86_01), weapon swings, guns and bow with reaction delay and bursts, and grab-and-throw. Knock-outs and hit reactions as before. Weapons drop when a man is killed or knocked out.
  - **Navigation.** Inside a room: platforms, stair flights, ledges and drops. Across rooms: a man hunting you follows through the door you took, arriving by the same door after the time it would take him to run there.
  - **Fairness.** Aim lags a moving target, shots scatter, rifles fire in short bursts, and a man won't fire through a mate.
- **Player health.** Hits land on the rig's segments (head ×2, limbs less) and leave layered wounds: cloth, skin, muscle and core for bullets and cuts, bruises for blows. You also get blood and knock-back. A HUD bar and red vignette show damage. Health recovers after 5 s out of combat. At 0 you collapse and respawn at the door you entered the room by; the room's men reset and the dead stay dead.
- **Performance** (native headless, QA `aiperf`: Lobby, 6 men, 4 fighting, 10 s, 3 runs). Same placement with the old walk-up men (`?legacyai`): physics 1.54–1.69 ms and process 0.37–0.47 ms per frame. With the AI: physics 2.60–2.93 ms and process 0.30–0.57 ms. The brains themselves cost about 6 µs; the extra physics time is the fighting itself (blows, blood, knock-back). Dangling objects (QA `dangles` tour): 39 → 8, process 0.47 → 0.35 ms and physics 1.93 → 1.77 ms.
- **Not done (approximations).** Enemies don't hang or swing from bars and chains, don't carry corpses or throw props, and don't roll. Flips are a showy chase move. Cover uses fixtures and furniture boxes only.

## Round 7 systems
- **Knock-outs**: punches, kicks and hammer blows add to a daze total: head x2.0, chest x0.6, belly or pelvis x0.8, limbs x0.3, per 75 kg m/s (decays 0.06/s). One blow over 70 kg m/s also knocks a man down. A knocked-out man goes limp but stays alive (a ragdoll you can carry) for 7 to 12 s. He then comes round and gets up over 1.8 s: his limbs blend from where they lie to a crouch, and then he stands. Blunt damage is 0.35 health per kg m/s, so a punch does about 6, which means 2 to 4 head punches knock a man out rather than kill him.
- **Injury reactions**: these are hand grips (arm IK to a point on the body) and trunk layers on top of the walk.
  - Shot in the neck: both hands go to the throat for 2.5 to 4 s.
  - Punched in the head: forearms come up in front of the face (and a raised hand can take the next punch).
  - Kicked or hit low: he doubles over with his hands on his groin.
  - Other wounds: he clutches the wound, with the other hand for an arm wound.
  - While guarding he walks at 35% speed.
  - A broken thigh or shin drops him onto a knee for 1.5 to 2.5 s instead of killing him. He only collapses from a spine, brain or pelvis hit, or at 0 health.
  - The step back now scales with the momentum of the hit, and the stagger lasts up to 2x longer.
- **Impact**: `Bullet.IMPACT_GAIN = 3` (it was 1, real). This is deliberate: real 5.56 momentum is invisible at this scale. The death shove is 1.1 m/s.
- **Weapons** (`weapons.gd` table, `armory.gd`, projectiles in `bullet.gd`):

  | Weapon | Load | Velocity / speed | Energy | Fire | Magazine / reload |
  |---|---|---|---|---|---|
  | Rifle 5.56 | 4 g | 910 m/s | 1656 J | 600 rpm auto | 30 / 2.2 s |
  | Handgun 9 mm | 8 g | 360 m/s | 518 J | semi, 0.12 s | 15 / 1.5 s |
  | Shotgun 12 ga 00 buck | 9 x 3.5 g pellets | 400 m/s | 2520 J | pump, 0.8 s | 6 shells, 0.55 s each, firing interrupts |
  | Bow | 26 g arrow | 80 m/s x draw (min 25%) | 83 J at full draw | released by the FIRE drag | none |

  - Spread: 0.012, 0.02, 0.035 and 0.004 rad.
  - Recoil: the momentum n m v, x1.4 for powder gas, pushes the shooter. The muzzle climbs 0.05, 0.14 and 0.3 rad per shot and recovers at 8/s, and the next round leaves along the climbed barrel.
  - Tissue parameters per projectile: stop speed (m/s), drag length factor, cut channel, and a hemorrhage factor (the arrow is 14).
  - Arrows fly under real gravity and stick in bodies (they move with the limb), walls and furniture, up to 12 at a time.
  - Melee weapons:

    | Weapon | Effective mass | Tip speed | Energy | Reach | Strike |
    |---|---|---|---|---|---|
    | Knife | 1.5 kg | 8 m/s | 48 J | 0.17 H | thrust |
    | Sword | 2.5 kg | 14 m/s | 245 J | 0.62 H | cut |
    | Axe | 3 kg | 13 m/s | 253 J | 0.5 H | chop |
    | Hammer | 2 kg | 14 m/s | 196 J | 0.34 H | blunt (daze or KO, bone breaks) |

  - Swing: a procedural hand target with a wind-up behind the head, a strike down through the aim and a recovery, with a trunk coil.
  - Contacts: rays from hilt to tip and from the last tip to the tip during the strike. Each man is hit once per swing.
  - Edges cut a wound channel. Over `Enemy.CHOP_J` (hand 60 J, forearm 140, neck 200, upper arm 220, shin 230, thigh 450) the limb or head comes off. The axe and the hammer break wood.
- **Crouch**: the `Pose.crouch` layer flexes the hips and knees and leans the trunk, the feet stay grounded, and the capsule shrinks by 0.28 H. Exposure is 5 rays (head, chest, hips, shins) from the nearest enemy's eyes through walls and furniture, every 0.25 s.
- **Jump**: standing-jump legs follow the flight phase. They push off (extended, toes pointed), draw the knees up over the apex and reach down for the floor, with a trunk drive and lean. In a flip the body opens for ~50 ms, then tucks and spins faster in the tuck (70% speed open, 100% tucked).
- **Stairs**: the floor slope from `get_floor_normal()` feeds `Pose.slope`. The trunk leans into the climb, the leading knee lifts and the soles are grounded on the slope line. Measured over the main stairs: mean sole gap 0.8 px, worst 5.9 px.
- **Ledge climb**: the hands hold the edge. The feet scramble up the wall face in alternating steps (leg IK, `Pose.foot_to`), then the near foot steps up onto the ledge while the body mantles over.
- **House**: 35 rooms and 39 links. Side doors are at floor or gallery height and there are 13 back doors. The house has 9 hubs, 5 loops, 3 dead ends, and stair halls at 4 levels. The furniture was cut from 66 to 27 pieces. More things hang from the ceilings (`dangle.gd` Verlet chains): bulbs, chains, meat hooks, lanterns, pots, plants, bags, rings, clothes, chimes, mobiles and wires. They swing when you or enemies brush them or a projectile crosses them, and sleep when still.
- **Perf** (native headless): average of 3 `--qa=perf` runs. Physics went from 3.67 ms to 3.43 ms per frame, and process went from 0.33 ms to 0.38 ms. The `woodperf` tour went from 1.39 to 1.30 ms of physics. A room shot to pieces went from 2.28 to 1.21 ms (-47%), and settling debris went from 1.93 to 0.59 ms (-70%).

## URL debug flags
`?autotest` (bot), `?status` (stats and input events in the console), `?indoor`, `?zoom=2`,
`?hd` (full device pixel ratio; by default the game renders at min(DPR, 1.25) x 0.85, i.e. ~15% fewer pixels per axis, and the browser upscales),
`?lab=tnt|channel|bone|shatter|sever|entrails|brain|heart|helmet|pierce|controls|one` (one stationary enemy, the player fires at a chosen spot; dice can be forced with `?channel=1`, `?shatter=1`, `?spill=1`, `?lat=0.3`; `?slowmo=0.2` slows time after the shot), `?helmet=1|0`, `?pierce=1|0`, `?knock=1|0`, `?split=1|0` (force those dice),
`?room=Kitchen` (start room, any name from the room list), `?at=x,y` (start position), `?noenemies`, `?qa=<scenario>` (scripted move tests, see Tests; add `&hold` to keep running), `?bench=N` (N extra idle enemies), `?dumplevel`.

## Physics numbers
- **Bullet**: 5.56x45 mm NATO M855, 4.0 g at 910 m/s (M4 carbine), E = 1656 J, 63,700 px/s at 70 px/m. Momentum the bullet loses inside a body, m x (v_in - v_out), is applied to that body (x `IMPACT_GAIN`, 3 since round 7, see Round 7 systems). Wood lets it through (see Armour, furniture). Player recoil is the real 0.045 m/s.
- **Body**: 80.7 kg (mean adult body mass, North America; Walpole et al. 2012, BMC Public Health 12:439), split with de Leva (1996) segment fractions: head 5.60 kg, upper trunk 12.88, middle trunk 13.18, lower trunk 9.01, upper arm 2.19, forearm 1.31, hand 0.49, thigh 11.43, shank 3.49, foot 1.11 kg (sum 80.7). Each rigid body's origin is its centroid (centre of mass).
- **Tissue**: velocity decays as exp(-path / 0.45 m) in soft tissue, exp(-path / 1.2 m) in lung. Bone absorbs a fixed energy (skull 120 J, ribs 50, spine 120-150, pelvis 200, femur 300, tibia 220, humerus 180, forearm 120, hand 50, foot 60) and deflects the bullet up to +-0.6 x absorbed/energy rad; below 120 m/s the bullet lodges.
- **Third axis**: each bullet path gets a random lateral position, and each bone/organ has a lateral band (spine ~12% of chest shots, heart left of centre, lungs either side, long bones the middle third of a limb).
- **Living hit reaction (real momentum as the base, amplified for readability, deliberately)**: a 4 g bullet at 910 m/s carries 3.6 kg m/s; on an 80.7 kg man that is 0.045 m/s and about 1 rad/s on the chest, which you would not see. The hit segment is kicked by the real angular impulse r x J, multiplied by 4 on the trunk and head (startle reflex), with at least 3.5 rad/s and at most 9 rad/s; a trunk or head hit always recoils away from the shot, limbs turn the real way. On top: the trunk and head are thrown back (2.4 rad/s), the enemy takes a reflexive step back (1.5 m/s, decaying) and staggers (slowed, no aiming) for 0.55 s. Blunt blows (thrown things, punches, kicks) use the same reaction scaled from their real momentum (x0.05, since a blow carries ~1000x a bullet's momentum); over 150 J they bruise / wound, over 185 J they can break a limb bone, over 70 kg m/s they knock the enemy down (knocked out since round 7). On death a 1.1 m/s shove on the upper body so the corpse falls back a bit. Damage = 0.03 x joules deposited x body-region multiplier.
- **Corpses only move from real forces** (round 4b). Root cause of the "invisible force": `Enemy._enforce_limits` (the hand-made joint-limit controller, round 3) kept running on a dead ragdoll. Resting against a floor or furniture, a joint beyond its limit made it push the child bone back every physics step; the contact pushed back, and the net result was a perpetual-motion ratchet (the spin impulses weren't momentum-neutral, and the position projection teleported bones). Measured natively: 0.6-139 px of drift in 10 s, up to 540 px/s, and bodies never slept. Fix: the limit controller now only runs while the enemy is alive, held / carried, still falling (first 2.5 s) or moving faster than 250 px/s; a settled corpse is left to gravity, contacts and the pin joints, so it comes to rest and sleeps. The controller itself is momentum-neutral now (net linear impulse removed, deadband, centre of mass kept on projection). Test `corpserest`: one corpse shot in the open and one lying against a table drift < 6 px over 10 s and sleep.
- **Head features belong to the head** (round 5). Root cause: hair, eye and mouth were drawn from fixed offsets *over* the head silhouette, not *inside* it. When the head was cut off, the neck stump kept the face; when the skull was cut or gibbed, the whole face was still drawn on every piece. Fix: `BodyDraw.head_features(shape)` clips the hair to the piece's shape and keeps the eye / mouth only if they lie inside it (the helmet likewise, `Armor.draw_on_head`), so the features exist only on the piece that really holds them and move with that RigidBody2D. Test `headdecor`: a severed head keeps hair + eye + mouth, drift 0.00 px while flying, the stump is bare, a skull cut in 3 puts the eye and mouth on exactly one piece each.
- **Thrown corpses fly as one tumbling body** (round 5). Root cause: `Grab._arm` put the ENEMY layer on every thrown bone so a thrown body hurts living enemies, but all bones of a ragdoll are on that layer, so the bones collided with *their own* mates (hand vs thigh, ...) and, with a random spin per bone, the body shoved itself apart mid-air (measured: |w| up to 347 rad/s, per-frame dv up to 2276 px/s, hips speed swinging 666 -> -14 -> 328 -> -969). Fix: collision exceptions between the thrown bones, only bones >= 4 kg are armed, and one rigid tumble about the centre of mass (spin follows the throw direction) is added to the mass-shared throw velocity. Test `throwcorpse` (full 81 kg corpse and an upper body without legs, 66 kg): centre of mass within 17 px/s of the ballistic arc while airborne, no reversal, air |w| < 12 rad/s, air dv < 60 px/s (touchdown frames excluded), lands and rests; the landing itself only has to stay below an explosion bound (|w| < 400 rad/s, dv < 1500 px/s: single-frame limb whips of 100-230 rad/s still happen on touchdown); the lighter body leaves faster. Pictures: `qa/round5/` (`qa/round5_shots.sh`).
- **Round 6, performance pass (a patch Gemini wrote)**. Its "complete" files were rewrites of a different code base (they lack `fragments`, `track_piece`, `split`, `cut_across`, `_fracture`, the melee/hang/ledge code, ...), so only the ideas were ported into the current files: `Game.set_arg` + empty-URL guard; HUD change signature as two exact ints instead of `hash([...])`; intestine ropes sleep when still and wake when the body they hang from moves, they pay out or the anchor is removed (test `ropes`); `BodyPart._hull` cached; enemy `_blocked` constants / mask set once, a standing enemy re-checks every 0.1 s, one camera rect per tick for the off-screen cull; one reused melee circle and a dedicated muzzle ray; the bullet reassigns `exclude` only when it grows (a `PhysicsRayQueryParameters2D` copies the array, so it must be reassigned after every append). Bench: `--qa=perf` (mean ms per frame).
- **Round 6b, animation layers (a second patch Gemini wrote)**. Its rig was a replacement (PPM 96, different parts, sine/IK instead of the mocap), so again only the ideas were ported, as procedural layers on top of the CMU mocap in `pose.gd` (`_layers`, `_plant`): supporting feet are locked to the floor with two-bone IK (no skating or sinking), and the walk cycle length comes from a measured stride table (`Pose.stride`) so the stance foot sweeps back exactly as far as the body moves; a landing drops the hips with a damped spring scaled by the impact speed (legs IK-bend); the torso leans with speed and acceleration; punch, kick and throw get a small wind-up / follow-through coil blended over the melee clip; the head is stabilised against chest pitch while aiming; idle breathing; sudden clip snaps are smoothed by a spring. Enemies get the stride table and foot planting. Skipped: the replacement rig, its ladder-climb and running-gait rewrites (the mocap already covers them), its guard hand and kick chamber (86_01 already has the chamber). Tests: `footslip` (support-foot slip per frame, sink, head pitch range) and `landing` (hip drop, settled after 0.9 s). Pictures: `qa/round6b/` (`qa/round6b_shots.sh`).
- **Enemies stop at furniture**: three rays (knee, waist, chest) 30 px ahead against walls AND props of 5 kg or more; blocked = stop walking and stand (no walking in place, no pushing; knock-back stops too). Test `enemyblock`.
- **Arterial spray stops 2-3 s after death**: each enemy's heart keeps beating for a random 2-3 s after death (`heart_stop`); then every bleeder on the body loses its pressure (spurting stops, a short weak ooze remains).

## Armour, furniture, carrying
- **Helmets** (half the enemies): ACH-style aramid shell, 1.45 kg. Real helmets are rated for handgun rounds and fragments, not 5.56 rifle fire; per the design brief they are treated as highly resistant: 25% of hits pierce (losing 60% of their energy) and go on into the skull and brain, the rest stop in the shell or glance off (keeping 20% of their energy). A stopped or glancing hit knocks the helmet off 60% of the time, with the bullet's real momentum (it becomes a loose, grabbable 1.45 kg body).
- **Wood** (`wood.gd`): tables (22 kg), chairs (6.5 kg), shelves (28 kg), crates (12 kg) are rigid bodies made of planks, each with a grain direction. Wood fails along the grain like the bone model: a shot passes through (~3% energy per cm), snaps thin members across the grain and splits wide boards lengthwise 35% of the time; an impact over 28 kg m/s from a moving body (thrown object, flying corpse) or a > 9 m/s hit against the level breaks it too. Every plank becomes its own piece (jagged ends, a long sliver), and pieces can break again while big enough.
- **Grabbing** (`grab.gd`): one rule for every loose body (group `grabbable`, or a corpse / severed piece) within reach; it only looks at the connected mass. Under 6 kg: held in the free hand on a pin joint, rifle stays in the trigger hand (you can fire). A ragdoll of 6 kg or more: fireman's carry, hips pinned to the shoulder, the rest drapes with physics. Anything else of 6 kg or more: carried in both hands. **Fireman's carry**: the pelvis is held kinematically on the right shoulder (tipped 0.5 rad down behind you, 3.6 cm behind the shoulder line), the trunk, arms and head hang down your back by gravity within their joint limits, the thighs are held forward over your chest and the shins hang in front; the neck has a little muscle tone so the head doesn't flop. Turning round mirrors the whole body about the shoulder in one step. Carried limbs are velocity-capped (25 rad/s, 10 m/s relative to you) and every dead ragdoll is capped at 40 rad/s / 36 m/s as a safety net: a jointed chain hung from a kinematic body used to blow up to NaN on the web build (float32) when gravity held a joint past its limit. Both of these sling the rifle (no firing) and slow you down. Throws are limited by human throwing work, 200 J at full draw: v = sqrt(2E/m), max 18 m/s, so a 5 kg head leaves at ~9 m/s and an 80.7 kg body at ~2.2 m/s (about a metre). Thrown things hit enemies with their momentum (flinch, damage, knocked down above 70 kg m/s) and smash furniture.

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

**Melee (round 4)**: CMU subject 86 take 01 (a long mixed sequence of everyday actions and martial-arts moves), retargeted to the side view by `mocap/make_melee.py`: **PUNCH** = frames 2140-2178 + 2208-2240 (a rear-hand cross, played on the near arm; the far arm stays on the rifle), **KICK** = frames 3592-3700 (a right front kick: chamber, extend, recoil). Both are body-relative and blended in and out over 0.25 of the clip, so walking or standing continues underneath (the punch drives only the arm and trunk; the kick drives the legs and trunk and slows you). The strike happens at the clip's moment of full extension: a 0.1 H circle at the fist / foot, with the striker's real momentum (punch 18 kg m/s, kick 55 kg m/s).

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
| `tex.gd` | Procedural textures (brick, rusty metal, concrete, steel beam, tile, plaster, planks, panelling, wallpaper) |
| `rooms.gd` | The house: every room's size, theme, fixtures, furniture, enemies, lamps, doors |
| `decor.gd` | Fixture shapes (sizes, collision, drawing) for ~44 kinds of furniture and decoration |
| `qa_driver.gd` | Scripted QA scenarios (`?qa=`) |
| `hud.gd` | Touch controls |
| `main.gd`, `game.gd`, `level.gd` | Scene, QA lab, shared helpers, room loading / doors / persistence |

## Level: the house (round 4)
One house of 35 rooms on five floors (basement, ground, first, second, attic) linked by doors at the room ends and by stair rooms (8 x 6.6 m flights with a landing). Real room sizes at 70 px/m: 962 m2 of floor, 284 m of walkable surface, ~254 m end to end (the round-3 level had 353 m), 24 enemies (none in some small rooms), 66 breakable furniture pieces plus ~44 kinds of fixed fixtures (kitchen counters, stove, fridge, beds, bath, toilet, sink, bookcases, piano, car, boiler, wine racks, gym kit...). Rooms (w x h, m): Garage 14x4, Workshop 6x3, Boiler room 5x3, Storage 7x3, Generator room 6x3, Wine cellar 6x3, Laundry 4x3, Basement stairs; Pantry 3x3, Kitchen 5x3, Dining room 6x3, Lobby 14x6.3 (with a gallery), Hallway 8x3, Living room 9x3, Music room 6x3, Conservatory 8x4, Main stairs; Landing 10x3, Bedroom 6x3, Shared bathroom 2.5x3, Second bedroom 5x3, Library 8x6.3, Nursery 4x3, Bathroom 3x3, Upper stairs; Upper hall 8x3, Master bedroom 8x3, En-suite 3.5x3, Office 6x3, Gym 9x4, Guest room 6x3, Linen closet 2.5x3, Attic stairs; Attic 16x3.4, Attic loft 8x3.4.

**Only one room exists at a time.** Walking into a door fades out (0.22 s), frees the room (its collision, furniture, enemies, blood, gore) and builds the next one. Minimal persistence per room: killed enemies stay dead, broken or carried-away furniture stays gone, blood decals are kept (capped). A body you carry goes through the door with you. The camera is 35% closer than round 3 (zoom 1.89); rooms narrower than the view are centred. The player walks in front of furniture (it only blocks thrown things, bodies and bullets); fixtures like the car, counters, desks and beds are solid and can be stood on. `qa/passable.py` checks that every walkable surface in every room is reachable from its doors and back, every door reaches the other, and every enemy can be reached.

**No lighting engine** (since round 3b): no flashlight, lamps, moonlight, shadows or darkness; everything is drawn unlit at the same full brightness. Lamp fixtures stay as decoration and hanging lamps can still be grabbed. The lit version is kept as git tag `lighting-r3`.

## Performance (round 4)
- One room at a time: ~1,700 Godot objects in the start room instead of ~3,700 for the whole round-3 level (-54%); physics bodies and enemies exist only in the room you are in.
- `physics/common/max_physics_steps_per_frame` 4 -> 2: a slow frame no longer triggers up to 4 physics steps (the "spiral" that made a laggy phone lag more); the game slows down slightly instead.
- Static room art is drawn once into one canvas item per room; blood redraws only while drops are in flight; the HUD redraws only when something on it changes.
- Lighting was removed in round 3b; the unused night-sky script is gone.
- Readout top-left: fps, frame time, kills.

## Tests
- `qa/check.sh`: compile check.
- `node qa/webtest.mjs '?status&controls' out.png`: tap-fire, FIRE keeps the aim, JUMP, double-tap run, the running leap, GRAB, PUNCH and KICK dead zones with the stick held (exits 1 on failure).
- `SHOTS=1000,2000 node qa/webtest.mjs '?lab=brain&zoom=5&slowmo=0.2' out.png`: screenshot series (`SYNC=regex` counts from a log line). Round 2 pictures are in `qa/round2/`, round 3 in `qa/round3/` (`qa/round3_shots.sh`).
- `qa/moves.sh` round 7 additions:
  - `doors`: the back door, the side door at gallery height, the balcony.
  - `ko`: punches to the head lead to a face guard, then a KO with the man alive, then he wakes and stands.
  - `weapons`: rounds per second, pellet count, energy = ½mv², reloads.
  - `bow`: a full draw gives 80 m/s and the flight is within 1 px of the analytic parabola; the arrow sticks.
  - `blades`: each melee weapon lands; an axe chop severs a forearm and the neck.
  - `crouch`: hip drop with the feet grounded, crouch-walk, fire and punch while crouched, exposure behind crates.
  - `stairs`: the soles follow the treads.
  - `woodperf`: furniture perf.

  `python3 qa/passable.py` also checks the room graph. Pictures are made by `qa/round7_shots.sh` into `qa/round7/*-montage.jpg`.
- `qa/moves.sh`: also round 4: `rooms` (door walk, carry a body through a door, room persistence, object count), `carrystable` (fireman's carry while standing, walking, running and turning: head behind, feet in front, no part turns more than half a revolution, pelvis on the shoulder), `carrydoor`, `throwhit` / `throwbody` (a thrown crate / body hurts a living enemy), `flinch` (a bullet makes a living enemy flinch, step back and stagger), `spray` (arterial jets stop 2-3 s after death), `punch`, `kick` (enemy hurt, chair broken), `meleebuttons` (dead zones + multi-touch), `hangkick`, `runmelee` (running kick keeps the support leg running, running punch, flying kick and punch, landing), `enemyblock`, `corpserest`. Round 4b pictures: `qa/round4b/` (`qa/round4b_shots.sh`). Pictures: `qa/round4_shots.sh` -> `qa/round4/`. Round-3 suite, native and headless. Flip to upright, hold = keep flipping, landing mid-flip rolls, ledge climb, hang + swing + one-handed fire, flip into a grab and out of it, two-handed carry + throw that breaks furniture, shooting furniture, the GRAB button dead zone + multi-touch, corpse fireman's carry (weak throw) + one-handed helmet, helmet stop/knock-off and pierce labs, and `qa/passable.py` (no impassable obstacles: every walkable surface reachable from the spawn and back).

## Hosting on GitHub Pages (built in CI)
The wasm is **not committed**. The Godot web template contains mbedTLS PEM marker strings (e.g. `-----BEGIN RSA PRIVATE KEY-----`). They are not keys, but secret scanners flag them. `.github/workflows/pages.yml` builds the game with Godot 4.7.2 on every push, runs `scripts/patch_wasm.sh` (replaces those dashes with `=`, same byte length) and deploys with GitHub Pages (Settings -> Pages -> Source: **GitHub Actions**).

- `main` branch -> https://mutil8me-source.github.io/Gore-shooter/
- `test` branch -> https://mutil8me-source.github.io/Gore-shooter/test/ (same site, built only if the branch exists; branch it from `main` so it has the workflow and `scripts/`)

Both builds are redeployed together on a push to either branch. You can also run the workflow by hand (Actions -> Run workflow).
