class_name Rooms
extends RefCounted
## The house: 35 rooms on five storeys (basement, ground, first, second, attic),
## realistic metric sizes (x 70 px/m). Round 7: the rooms form a GRAPH, not a line
## (LINKS): side doors at floor or gallery height (a wall can have two), and back
## doors in the back wall (stand in front, push the stick up) that lead into side
## rooms. Hubs (Lobby, Library, Upper hall) branch, and there are loops between the
## storeys (two stair routes up from the ground floor, the loft ladder down).
## Stair halls climb one storey (3.3 m): lower door on the left, upper landing door on the right.
## Units: metres, x from the inner face of the left wall, heights above the floor.
## Keys: w, h = inner width / ceiling height; t = theme; s = extra solid rects
## [x, top, w, thick]; ramp = stair flights [x0, y0, x1, y1]; f = fixtures
## [kind, x, (w)] (Decor); wd = breakable wooden furniture [kind, x, (stand height)];
## foes = enemy x (or [x, y]); lamps = [x, drop] (drop > 0: hanging, can be grabbed);
## qa = named test points [x, y]; hang = dangling things [x, length m, kind] (Dangle).

const STOREY := 3.3
const DOOR_H := 2.2               # door opening height
## theme: [wall texture, wall tint, floor texture, floor tint]
const THEMES := {
	"garage": ["concrete", Color(0.75, 0.75, 0.78), "concrete", Color(0.62, 0.62, 0.64)],
	"cellar": ["brick", Color(0.8, 0.72, 0.68), "concrete", Color(0.55, 0.53, 0.5)],
	"tile": ["tile", Color(0.86, 0.92, 0.95), "tile", Color(0.7, 0.72, 0.74)],
	"kitchen": ["tile", Color(0.98, 0.95, 0.85), "tile", Color(0.62, 0.55, 0.5)],
	"living": ["paper", Color(0.95, 0.88, 0.78), "planks", Color(1, 1, 1)],
	"blue": ["paper", Color(0.78, 0.85, 0.95), "planks", Color(0.9, 0.9, 0.9)],
	"green": ["plaster", Color(0.8, 0.9, 0.78), "planks", Color(1, 1, 1)],
	"plaster": ["plaster", Color(0.96, 0.94, 0.9), "planks", Color(0.85, 0.82, 0.8)],
	"study": ["panel", Color(1, 1, 1), "planks", Color(0.8, 0.75, 0.7)],
	"lobby": ["plaster", Color(0.98, 0.93, 0.85), "tile", Color(0.85, 0.8, 0.72)],
	"attic": ["panel", Color(0.85, 0.8, 0.75), "planks", Color(0.75, 0.7, 0.65)],
	"stair": ["plaster", Color(0.9, 0.88, 0.84), "planks", Color(0.8, 0.76, 0.72)],
}
const STAIRS := {"hang": [[2.0, 1.2, "lantern"]], "w": 8.0, "h": 6.6, "t": "stair", "ramp": [[1.2, 0.0, 6.4, 3.3]], "s": [[6.4, 3.3, 1.6, 0.3]],
	"f": [["painting", 3.0], ["window", 5.6]], "lamps": [[4.0, 0.0]]}

## Door links: [room, side, a, (b)] <-> [room, side, a, (b)]. Side "L" / "R": a = door floor
## height (m). Side "B" (back wall): a = x (m), b = floor height (default 0).
const LINKS := [
	# basement (a loop: garage - workshop - storage - wine cellar - laundry - boiler room - garage loft)
	[["Garage", "R", 0.0], ["Workshop", "L", 0.0]],
	[["Garage", "B", 13.2, 2.1], ["Boiler room", "B", 4.3]],
	[["Workshop", "R", 0.0], ["Storage", "L", 0.0]],
	[["Storage", "R", 0.0], ["Generator room", "L", 0.0]],
	[["Storage", "B", 4.9], ["Wine cellar", "L", 0.0]],
	[["Wine cellar", "R", 0.0], ["Laundry", "L", 0.0]],
	[["Laundry", "R", 0.0], ["Boiler room", "L", 0.0]],
	[["Generator room", "R", 0.0], ["Basement stairs", "L", 0.0]],
	# ground floor (the lobby is the hub: dining room, hallway, music room, the balcony up to the landing)
	[["Basement stairs", "R", 3.3], ["Pantry", "L", 0.0]],
	[["Pantry", "R", 0.0], ["Kitchen", "L", 0.0]],
	[["Kitchen", "R", 0.0], ["Dining room", "L", 0.0]],
	[["Dining room", "R", 0.0], ["Lobby", "L", 0.0]],
	[["Lobby", "R", 0.0], ["Hallway", "L", 0.0]],
	[["Lobby", "R", 3.3], ["Landing", "L", 0.0]],
	[["Lobby", "B", 3.4], ["Music room", "L", 0.0]],
	[["Hallway", "B", 5.8], ["Music room", "R", 0.0]],
	[["Hallway", "R", 0.0], ["Living room", "L", 0.0]],
	[["Living room", "R", 0.0], ["Conservatory", "L", 0.0]],
	[["Conservatory", "R", 0.0], ["Main stairs", "L", 0.0]],
	# first floor (two ways up: the lobby balcony and the main stairs; the library gallery leads on up)
	[["Main stairs", "R", 3.3], ["Bathroom", "L", 0.0]],
	[["Landing", "R", 0.0], ["Bedroom", "L", 0.0]],
	[["Landing", "B", 5.6], ["Shared bathroom", "L", 0.0]],
	[["Bedroom", "R", 0.0], ["Second bedroom", "L", 0.0]],
	[["Second bedroom", "R", 0.0], ["Library", "L", 0.0]],
	[["Library", "R", 0.0], ["Nursery", "L", 0.0]],
	[["Nursery", "B", 3.3], ["Bathroom", "B", 2.1]],
	[["Nursery", "R", 0.0], ["Upper stairs", "L", 0.0]],
	[["Library", "L", 3.3], ["Upper hall", "R", 0.0]],
	# second floor (the upper hall branches into the bedroom wing and the office wing)
	[["Upper stairs", "R", 3.3], ["Upper hall", "L", 0.0]],
	[["Upper hall", "B", 2.6], ["Master bedroom", "L", 0.0]],
	[["Upper hall", "B", 5.4], ["Office", "L", 0.0]],
	[["Master bedroom", "R", 0.0], ["En-suite", "L", 0.0]],
	[["Office", "R", 0.0], ["Gym", "L", 0.0]],
	[["Gym", "R", 0.0], ["Guest room", "L", 0.0]],
	[["Gym", "B", 8.0], ["Linen closet", "L", 0.0]],
	[["Guest room", "R", 0.0], ["Attic stairs", "L", 0.0]],
	# attic (and the loft ladder back down into the master bedroom)
	[["Attic stairs", "R", 3.3], ["Attic", "L", 0.0]],
	[["Attic", "R", 0.0], ["Attic loft", "L", 0.0]],
	[["Attic loft", "B", 2.6], ["Master bedroom", "B", 5.6]],
]

const ROOMS := {
	# ---- basement
	"Garage": {"hang": [[2.2, 1.2, "chain"], [10.0, 0.8, "bulb"]], "w": 14.0, "h": 4.0, "t": "garage", "f": [["car", 0.2], ["toolboard", 5.2], ["cans", 9.4]],
		"s": [[12.3, 2.1, 1.7, 0.3]], "wd": [["table", 7.0], ["crate", 11.2]],
		"foes": [5.2, 9.6], "lamps": [[8.3, 1.1], [3.0, 0.0]],
		"qa": {"spawn": [5.0, 0.0], "flip": [5.4, 0.0], "hang": [8.3, 0.0], "ledge": [12.09, 0.0], "ledge_top": [12.6, 2.1], "carry": [10.63, 0.0], "shoot": [4.86, 0.0]}},
	"Workshop": {"hang": [[1.8, 0.9, "bulb"], [4.2, 1.0, "chain"]], "w": 6.0, "h": 3.0, "t": "garage", "f": [["workbench", 1.0], ["toolboard", 1.2], ["pipes", 0.0, 6.0]],
		"wd": [["shelf", 4.9]], "foes": [4.2], "lamps": [[3.0, 0.0]]},
	"Boiler room": {"hang": [[1.0, 0.7, "wires"]], "w": 5.0, "h": 3.0, "t": "cellar", "f": [["boiler", 1.4], ["tank", 3.2], ["pipes", 0.0, 5.0]], "lamps": [[2.5, 0.0]]},
	"Storage": {"hang": [[1.4, 1.1, "meat"], [2.3, 1.1, "meat"]], "w": 7.0, "h": 3.0, "t": "cellar", "f": [["shelves", 0.6, 2.4]],
		"wd": [["crate", 3.6], ["shelf", 6.2]], "foes": [5.0], "lamps": [[3.5, 0.0]]},
	"Generator room": {"hang": [[3.6, 0.8, "wires"], [1.0, 0.6, "bulb"]], "w": 6.0, "h": 3.0, "t": "garage", "f": [["generator", 2.0], ["cans", 4.8], ["pipes", 0.0, 6.0]], "foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Wine cellar": {"hang": [[1.8, 0.6, "lantern"]], "w": 6.0, "h": 3.0, "t": "cellar", "f": [["racks", 0.6, 2.0], ["racks", 4.0, 1.6]],
		"wd": [["barrel", 2.9]], "foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Laundry": {"hang": [[1.0, 0.9, "clothes"], [3.2, 0.9, "clothes"]], "w": 4.0, "h": 3.0, "t": "tile", "f": [["washer", 0.9], ["dryer", 1.6], ["basin", 2.7], ["shelves", 0.8, 1.6]], "lamps": [[2.0, 0.0]]},
	"Basement stairs": STAIRS,
	# ---- ground floor
	"Pantry": {"hang": [[2.4, 0.7, "pot"]], "w": 3.0, "h": 3.0, "t": "kitchen", "f": [["shelves", 0.5, 2.0]], "lamps": [[1.5, 0.0]]},
	"Kitchen": {"hang": [[1.6, 0.5, "pot"], [2.3, 0.6, "pot"]], "w": 5.0, "h": 3.0, "t": "kitchen", "f": [["counter", 0.9, 2.4], ["stove", 3.3], ["upper", 0.9, 3.0], ["fridge", 4.0]],
		"foes": [4.3], "lamps": [[2.5, 0.0]]},
	"Dining room": {"w": 6.0, "h": 3.0, "t": "living", "f": [["painting", 2.6], ["window", 4.6], ["sideboard", 0.8]],
		"wd": [["table", 3.0], ["chair", 2.3]], "foes": [4.8], "lamps": [[3.0, 0.0]]},
	"Lobby": {"hang": [[7.8, 1.6, "plant"]], "w": 14.0, "h": 6.3, "t": "lobby", "s": [[8.5, 3.3, 5.5, 0.3]],
		"f": [["planter", 7.2], ["reception", 9.4], ["railing", 8.5, 5.5], ["plant", 0.6], ["painting", 1.9], ["window", 5.0], ["clock", 13.2]],
		"wd": [["chair", 1.5], ["bench", 12.0, 3.3]], "foes": [6.0, [11.5, 3.3]], "lamps": [[4.5, 2.4], [11.0, 0.0]],
		"qa": {"lab": [2.0, 0.0], "spawn": [2.0, 0.0], "chandelier": [4.5, 0.0]}},
	"Hallway": {"hang": [[4.0, 0.7, "lantern"]], "w": 8.0, "h": 3.0, "t": "living", "f": [["coatrack", 0.9], ["console", 3.2], ["painting", 6.9], ["rug", 2.0, 4.0]],
		"wd": [["bench", 6.5]], "foes": [5.4], "lamps": [[2.5, 0.0], [5.5, 0.0]]},
	"Living room": {"hang": [[7.6, 0.6, "plant"]], "w": 9.0, "h": 3.0, "t": "green", "f": [["sofa", 1.4], ["armchair", 4.4], ["fireplace", 6.0], ["tv", 1.8], ["rug", 1.0, 5.0], ["window", 3.6]],
		"wd": [["coffee", 2.4]], "foes": [6.2], "lamps": [[4.5, 0.0]]},
	"Music room": {"hang": [[2.5, 0.5, "chime"]], "w": 6.0, "h": 3.0, "t": "study", "f": [["piano", 1.4], ["painting", 4.2]], "wd": [["chair", 4.8]], "lamps": [[3.0, 0.0]]},
	"Conservatory": {"hang": [[2.0, 1.0, "plant"], [6.8, 1.0, "plant"]], "w": 8.0, "h": 4.0, "t": "green", "f": [["window", 1.0], ["window", 2.6], ["window", 4.2], ["window", 5.8], ["plant", 0.8], ["plant", 7.0], ["planter", 3.6]],
		"wd": [["table", 5.6]], "foes": [5.0], "lamps": [[4.0, 1.1]]},
	"Main stairs": STAIRS,
	# ---- first floor
	"Landing": {"hang": [[5.0, 0.8, "lantern"]], "w": 10.0, "h": 3.0, "t": "blue", "f": [["clock", 1.0], ["console", 4.0], ["painting", 4.2], ["painting", 7.4], ["rug", 2.0, 6.0]],
		"foes": [6.2], "lamps": [[3.0, 0.0], [7.0, 0.0]]},
	"Bedroom": {"hang": [[1.6, 0.6, "chime"]], "w": 6.0, "h": 3.0, "t": "blue", "f": [["window", 1.0], ["painting", 3.0]], "wd": [["bed", 2.8]],
		"foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Shared bathroom": {"w": 2.5, "h": 3.0, "t": "tile", "f": [["tub", 0.55], ["toilet", 2.05], ["basin", 0.7]], "lamps": [[1.25, 0.0]]},
	"Second bedroom": {"w": 5.0, "h": 3.0, "t": "green", "f": [["window", 2.2]], "wd": [["desk", 4.3]], "lamps": [[2.5, 0.0]]},
	"Library": {"hang": [[4.8, 2.5, "lantern"]], "w": 8.0, "h": 6.3, "t": "study", "s": [[0.0, 3.3, 3.5, 0.3]],
		"f": [["bookwall", 0.0, 3.5], ["bookwall", 4.3, 1.2], ["bookwall", 6.8, 1.2], ["desk_s", 3.8], ["railing", 0.0, 3.5], ["window", 5.6]],
		"wd": [["chair", 5.6]], "foes": [6.4, [2.0, 3.3]], "lamps": [[6.0, 2.0]]},
	"Nursery": {"hang": [[1.6, 0.7, "mobile"]], "w": 4.0, "h": 3.0, "t": "blue", "f": [["window", 0.9], ["toys", 2.6]], "wd": [["crib", 1.6]], "lamps": [[2.0, 0.0]]},
	"Bathroom": {"w": 3.0, "h": 3.0, "t": "tile", "f": [["shower", 0.5], ["toilet", 1.8], ["basin", 2.4]], "lamps": [[1.5, 0.0]]},
	"Upper stairs": STAIRS,
	# ---- second floor
	"Upper hall": {"w": 8.0, "h": 3.0, "t": "plaster", "f": [["painting", 0.6], ["painting", 6.6], ["console", 3.5], ["rug", 1.0, 6.0]],
		"foes": [5.0], "lamps": [[2.0, 0.0], [6.0, 0.0]]},
	"Master bedroom": {"hang": [[6.0, 0.6, "chime"]], "w": 8.0, "h": 3.0, "t": "living", "f": [["window", 1.2], ["armchair", 6.6], ["painting", 4.0]],
		"wd": [["bed", 3.2]], "foes": [5.6], "lamps": [[4.0, 0.0]]},
	"En-suite": {"w": 3.5, "h": 3.0, "t": "tile", "f": [["tub", 0.8], ["basin", 2.8], ["toilet", 3.2]], "lamps": [[1.75, 0.0]]},
	"Office": {"hang": [[4.6, 0.6, "bulb"]], "w": 6.0, "h": 3.0, "t": "study", "f": [["window", 1.0], ["painting", 4.5], ["cabinet", 0.6]],
		"wd": [["desk", 2.8]], "foes": [4.4], "lamps": [[3.0, 0.0]]},
	"Gym": {"hang": [[7.6, 1.0, "bag"], [2.0, 1.6, "rings"]], "w": 9.0, "h": 4.0, "t": "plaster", "f": [["treadmill", 1.0], ["weights", 4.0], ["window", 5.4]],
		"wd": [["bench", 3.2]], "foes": [6.6], "lamps": [[6.0, 1.1]]},
	"Guest room": {"hang": [[4.0, 0.6, "chime"]], "w": 6.0, "h": 3.0, "t": "green", "f": [["window", 4.6], ["painting", 1.6]], "wd": [["bed", 2.6]], "lamps": [[3.0, 0.0]]},
	"Linen closet": {"w": 2.5, "h": 3.0, "t": "plaster", "f": [["shelves", 0.4, 1.7]], "lamps": [[1.25, 0.0]]},
	"Attic stairs": STAIRS,
	# ---- attic
	"Attic": {"hang": [[3.0, 1.0, "bulb"], [13.6, 1.2, "wires"], [8.8, 0.9, "chain"]], "w": 16.0, "h": 3.4, "t": "attic", "s": [[2.0, 2.6, 3.0, 0.2], [7.0, 2.6, 3.0, 0.2], [12.0, 2.6, 3.0, 0.2]],
		"f": [["window", 9.4]], "wd": [["crate", 5.6], ["chair", 8.2], ["table", 10.3]],
		"foes": [8.0, 13.0], "lamps": [[5.6, 0.6], [11.0, 0.6]]},
	"Attic loft": {"hang": [[6.8, 1.0, "bulb"]], "w": 8.0, "h": 3.4, "t": "attic", "s": [[3.0, 2.6, 2.5, 0.2]], "wd": [["crate", 1.4], ["barrel", 6.0]],
		"foes": [5.0], "lamps": [[4.0, 0.6]]},
}

## Doors of every room (built once from LINKS): room -> Array of
## {side (-1 L, +1 R, 0 back), y (m), x (m, back doors), to (room), k (index of the door there)}.
static var _doors := {}
static func doors(name: String) -> Array:
	if _doors.is_empty():
		for n in ROOMS:
			_doors[n] = []
		for l in LINKS:
			for e in 2:
				var a: Array = l[e]
				var d := {"side": {"L": -1, "R": 1, "B": 0}[a[1]], "y": a[2] if a[1] != "B" else (a[3] if a.size() > 3 else 0.0),
					"x": a[2] if a[1] == "B" else 0.0, "to": l[1 - e][0]}
				_doors[a[0]].append(d)
		for l in LINKS:   # far door index
			for e in 2:
				_doors[l[e][0]][_find(l[e])]["k"] = _find(l[1 - e])
	return _doors[name]

static func _find(a: Array) -> int:
	var ds: Array = _doors[a[0]]
	var side: int = {"L": -1, "R": 1, "B": 0}[a[1]]
	for i in ds.size():
		var d: Dictionary = ds[i]
		if d.side == side and is_equal_approx(d.x if side == 0 else d.y, a[2]):
			return i
	return -1

## Door floor heights (m) on a side wall (-1 / +1).
static func wall_doors(name: String, side: int) -> Array:
	var out := []
	for d in doors(name):
		if d.side == side:
			out.append(d.y)
	return out
