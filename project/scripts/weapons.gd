class_name Weapons
## Round 7 weapon table: real-world figures, used as-is by the projectile / blade code.
##  * Projectiles (Bullet): m kg, v m/s muzzle velocity, n per shot, spread rad (1 sigma-ish
##    half-angle), interval s between shots, auto, mag rounds, reload s, rise rad of muzzle
##    climb per shot (recoil momentum n m v pushes the shooter too), and the tissue
##    parameters handed to BodyPart.take_hit: stop (m/s below which it lodges), flesh (drag
##    length factor: a ball slows faster than a spitzer, an arrow slides through), cut (an
##    edge opens a channel along the whole path), dmg (hemorrhage factor per J deposited -
##    an arrow kills by bleeding, not by energy).
##  * Bow: the arrow speed scales with the draw (stored energy ~ draw^2, so v ~ draw).
##  * Melee: em kg effective mass at the point of contact, tv m/s tip speed, reach (in H),
##    t s swing time, blade = cut (knife, sword) / chop (axe: heavy edge, bites deep, can
##    sever) / blunt (hammer: momentum, daze, broken bones - no cut).

enum { RIFLE, HANDGUN, SHOTGUN, BOW, KNIFE, SWORD, AXE, HAMMER }

const W: Array[Dictionary] = [
	{"name": "RIFLE 5.56", "kind": "gun", "m": 0.004, "v": 910.0, "n": 1, "spread": 0.012, "interval": 0.1, "auto": true,
		"mag": 30, "reload": 2.2, "rise": 0.05, "len": 0.5, "stop": 120.0, "flesh": 1.0},
	{"name": "HANDGUN 9mm", "kind": "gun", "m": 0.008, "v": 360.0, "n": 1, "spread": 0.02, "interval": 0.12, "auto": false,
		"mag": 15, "reload": 1.5, "rise": 0.14, "len": 0.15, "stop": 60.0, "flesh": 1.1},
	{"name": "SHOTGUN 12ga", "kind": "gun", "m": 0.0035, "v": 400.0, "n": 9, "spread": 0.035, "interval": 0.8, "auto": false,
		"mag": 6, "reload": 0.55, "per_round": true, "rise": 0.3, "len": 0.55, "stop": 50.0, "flesh": 0.55},
	{"name": "BOW", "kind": "bow", "m": 0.026, "v": 80.0, "n": 1, "spread": 0.004, "interval": 0.35, "auto": false,
		"mag": 0, "reload": 0.0, "rise": 0.0, "len": 0.0, "stop": 12.0, "flesh": 3.0, "cut": true, "dmg": 14.0},
	{"name": "KNIFE", "kind": "melee", "em": 1.5, "tv": 8.0, "reach": 0.17, "t": 0.32, "blade": "cut", "stop": 2.0, "flesh": 0.06, "dmg": 9.0},
	{"name": "SWORD", "kind": "melee", "em": 2.5, "tv": 14.0, "reach": 0.62, "t": 0.5, "blade": "cut", "stop": 3.0, "flesh": 0.12, "dmg": 4.0},
	{"name": "AXE", "kind": "melee", "em": 3.0, "tv": 13.0, "reach": 0.5, "t": 0.62, "blade": "chop", "stop": 3.0, "flesh": 0.12, "dmg": 4.0},
	{"name": "HAMMER", "kind": "melee", "em": 2.0, "tv": 14.0, "reach": 0.34, "t": 0.55, "blade": "blunt"},
]

## Projectile parameters for take_hit / on_part_hit.
static func proj(w: Dictionary) -> Dictionary:
	return {"m": w["m"], "stop": w["stop"], "flesh": w["flesh"], "cut": w.get("cut", false),
		"dmg": w.get("dmg", 1.0), "arrow": w["kind"] == "bow"}

## Muzzle energy per shot (J) and recoil momentum (kg m/s): reported by the QA test.
static func energy(w: Dictionary) -> float:
	return 0.5 * float(w.get("m", 0.0)) * float(w.get("v", 0.0)) ** 2 * int(w.get("n", 1))
