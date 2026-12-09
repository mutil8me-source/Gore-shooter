class_name Rooms
extends RefCounted
## The house: 35 rooms on five storeys (basement, ground, first, second, attic),
## realistic metric sizes (x 70 px/m). ORDER is the walk through the house:
## room k's right-hand door opens into room k+1's left-hand door. Stair halls
## climb one storey (3.3 m): lower door on the left, upper landing door on the right.
## Units: metres, x from the inner face of the left wall, heights above the floor.
## Keys: w, h = inner width / ceiling height; t = theme; s = extra solid rects
## [x, top, w, thick]; ramp = stair flights [x0, y0, x1, y1]; f = fixtures
## [kind, x, (w)] (Decor); wd = breakable wooden furniture [kind, x, (stand height)];
## foes = enemy x (or [x, y]); lamps = [x, drop] (drop > 0: hanging, can be grabbed);
## qa = named test points [x, y].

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
const STAIRS := {"w": 8.0, "h": 6.6, "t": "stair", "ramp": [[1.2, 0.0, 6.4, 3.3]], "s": [[6.4, 3.3, 1.6, 0.3]],
	"f": [["painting", 3.0], ["window", 5.6]], "lamps": [[4.0, 0.0]]}

const ORDER := ["Garage", "Workshop", "Boiler room", "Storage", "Generator room", "Wine cellar", "Laundry", "Basement stairs",
	"Pantry", "Kitchen", "Dining room", "Lobby", "Hallway", "Living room", "Music room", "Conservatory", "Main stairs",
	"Landing", "Bedroom", "Shared bathroom", "Second bedroom", "Library", "Nursery", "Bathroom", "Upper stairs",
	"Upper hall", "Master bedroom", "En-suite", "Office", "Gym", "Guest room", "Linen closet", "Attic stairs",
	"Attic", "Attic loft"]

const ROOMS := {
	# ---- basement
	"Garage": {"w": 14.0, "h": 4.0, "t": "garage", "f": [["car", 0.2], ["toolboard", 5.2], ["cans", 9.4]],
		"s": [[12.3, 2.1, 1.7, 0.3]], "wd": [["table", 7.0], ["chair", 6.2], ["chair", 7.8], ["crate", 11.2], ["crate", 11.85], ["crate", 11.52, 0.57]],
		"foes": [5.2, 9.6], "lamps": [[8.3, 1.1], [3.0, 0.0]],
		"qa": {"spawn": [5.0, 0.0], "flip": [5.4, 0.0], "hang": [8.3, 0.0], "ledge": [12.09, 0.0], "ledge_top": [12.6, 2.1], "carry": [10.63, 0.0], "shoot": [4.86, 0.0]}},
	"Workshop": {"w": 6.0, "h": 3.0, "t": "garage", "f": [["workbench", 1.0], ["toolboard", 1.2], ["pipes", 0.0, 6.0]],
		"wd": [["shelf", 4.9], ["stool", 3.4]], "foes": [4.2], "lamps": [[3.0, 0.0]]},
	"Boiler room": {"w": 5.0, "h": 3.0, "t": "cellar", "f": [["boiler", 1.4], ["tank", 3.2], ["pipes", 0.0, 5.0]], "lamps": [[2.5, 0.0]]},
	"Storage": {"w": 7.0, "h": 3.0, "t": "cellar", "f": [["shelves", 0.6, 2.4]],
		"wd": [["crate", 3.6], ["crate", 4.1], ["crate", 3.85, 0.57], ["shelf", 6.2], ["crate", 1.4]], "foes": [5.0], "lamps": [[3.5, 0.0]]},
	"Generator room": {"w": 6.0, "h": 3.0, "t": "garage", "f": [["generator", 2.0], ["cans", 4.8], ["pipes", 0.0, 6.0]], "foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Wine cellar": {"w": 6.0, "h": 3.0, "t": "cellar", "f": [["racks", 0.6, 2.0], ["racks", 4.0, 1.6]],
		"wd": [["barrel", 2.9], ["barrel", 3.6], ["stool", 1.8]], "foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Laundry": {"w": 4.0, "h": 3.0, "t": "tile", "f": [["washer", 0.9], ["dryer", 1.6], ["basin", 2.7], ["shelves", 0.8, 1.6]], "lamps": [[2.0, 0.0]]},
	"Basement stairs": STAIRS,
	# ---- ground floor
	"Pantry": {"w": 3.0, "h": 3.0, "t": "kitchen", "f": [["shelves", 0.5, 2.0]], "wd": [["crate", 1.5]], "lamps": [[1.5, 0.0]]},
	"Kitchen": {"w": 5.0, "h": 3.0, "t": "kitchen", "f": [["counter", 0.9, 2.4], ["stove", 3.3], ["upper", 0.9, 3.0], ["fridge", 4.0]],
		"wd": [["stool", 4.6]], "foes": [4.3], "lamps": [[2.5, 0.0]]},
	"Dining room": {"w": 6.0, "h": 3.0, "t": "living", "f": [["painting", 2.6], ["window", 4.6], ["sideboard", 0.8]],
		"wd": [["table", 3.0], ["chair", 2.3], ["chair", 3.7]], "foes": [4.8], "lamps": [[3.0, 0.0]]},
	"Lobby": {"w": 14.0, "h": 6.3, "t": "lobby", "s": [[8.5, 3.3, 5.5, 0.3]],
		"f": [["planter", 7.2], ["reception", 9.4], ["railing", 8.5, 5.5], ["plant", 0.6], ["painting", 3.2], ["window", 5.0], ["clock", 13.2]],
		"wd": [["chair", 1.5], ["chair", 2.2], ["bench", 12.0, 3.3]], "foes": [6.0, [11.5, 3.3]], "lamps": [[4.5, 2.4], [11.0, 0.0]],
		"qa": {"lab": [2.0, 0.0], "spawn": [2.0, 0.0], "chandelier": [4.5, 0.0]}},
	"Hallway": {"w": 8.0, "h": 3.0, "t": "living", "f": [["coatrack", 0.9], ["console", 3.2], ["painting", 5.4], ["rug", 2.0, 4.0]],
		"wd": [["bench", 6.5]], "foes": [5.4], "lamps": [[2.5, 0.0], [5.5, 0.0]]},
	"Living room": {"w": 9.0, "h": 3.0, "t": "green", "f": [["sofa", 1.4], ["armchair", 4.4], ["fireplace", 6.0], ["tv", 1.8], ["rug", 1.0, 5.0], ["window", 3.6]],
		"wd": [["coffee", 2.4], ["bookcase", 8.2]], "foes": [6.2], "lamps": [[4.5, 0.0]]},
	"Music room": {"w": 6.0, "h": 3.0, "t": "study", "f": [["piano", 1.4], ["painting", 4.2]], "wd": [["stool", 3.4], ["chair", 4.8]], "lamps": [[3.0, 0.0]]},
	"Conservatory": {"w": 8.0, "h": 4.0, "t": "green", "f": [["window", 1.0], ["window", 2.6], ["window", 4.2], ["window", 5.8], ["plant", 0.8], ["plant", 7.0], ["planter", 3.6]],
		"wd": [["bench", 2.0], ["table", 5.6], ["chair", 6.3]], "foes": [5.0], "lamps": [[4.0, 1.1]]},
	"Main stairs": STAIRS,
	# ---- first floor
	"Landing": {"w": 10.0, "h": 3.0, "t": "blue", "f": [["clock", 1.0], ["console", 4.0], ["painting", 4.2], ["painting", 7.4], ["rug", 2.0, 6.0]],
		"wd": [["bench", 8.2]], "foes": [6.2], "lamps": [[3.0, 0.0], [7.0, 0.0]]},
	"Bedroom": {"w": 6.0, "h": 3.0, "t": "blue", "f": [["window", 1.0], ["painting", 3.0]], "wd": [["bed", 2.8], ["nightstand", 4.2], ["wardrobe", 5.2]],
		"foes": [4.6], "lamps": [[3.0, 0.0]]},
	"Shared bathroom": {"w": 2.5, "h": 3.0, "t": "tile", "f": [["tub", 0.55], ["toilet", 2.05], ["basin", 0.7]], "lamps": [[1.25, 0.0]]},
	"Second bedroom": {"w": 5.0, "h": 3.0, "t": "green", "f": [["window", 2.2]], "wd": [["bed", 2.0], ["nightstand", 3.4], ["desk", 4.3]], "lamps": [[2.5, 0.0]]},
	"Library": {"w": 8.0, "h": 6.3, "t": "study", "s": [[0.0, 3.3, 3.5, 0.3]],
		"f": [["bookwall", 0.0, 3.5], ["bookwall", 4.3, 1.2], ["bookwall", 6.8, 1.2], ["desk_s", 3.8], ["railing", 0.0, 3.5], ["window", 5.6]],
		"wd": [["chair", 5.6], ["bookcase", 1.2, 3.3]], "foes": [6.4, [2.0, 3.3]], "lamps": [[6.0, 2.0]]},
	"Nursery": {"w": 4.0, "h": 3.0, "t": "blue", "f": [["window", 0.9], ["toys", 2.6]], "wd": [["crib", 1.6], ["chair", 3.3]], "lamps": [[2.0, 0.0]]},
	"Bathroom": {"w": 3.0, "h": 3.0, "t": "tile", "f": [["shower", 0.5], ["toilet", 1.8], ["basin", 2.4]], "lamps": [[1.5, 0.0]]},
	"Upper stairs": STAIRS,
	# ---- second floor
	"Upper hall": {"w": 8.0, "h": 3.0, "t": "plaster", "f": [["painting", 2.0], ["painting", 5.0], ["console", 3.5], ["rug", 1.0, 6.0]],
		"wd": [["bench", 6.6]], "foes": [5.0], "lamps": [[2.0, 0.0], [6.0, 0.0]]},
	"Master bedroom": {"w": 8.0, "h": 3.0, "t": "living", "f": [["window", 1.2], ["armchair", 6.6], ["painting", 4.0]],
		"wd": [["bed", 3.2], ["nightstand", 1.8], ["nightstand", 4.6], ["wardrobe", 7.4]], "foes": [5.6], "lamps": [[4.0, 0.0]]},
	"En-suite": {"w": 3.5, "h": 3.0, "t": "tile", "f": [["tub", 0.8], ["basin", 2.8], ["toilet", 3.2]], "lamps": [[1.75, 0.0]]},
	"Office": {"w": 6.0, "h": 3.0, "t": "study", "f": [["window", 1.0], ["painting", 4.5], ["cabinet", 0.6]],
		"wd": [["desk", 2.8], ["chair", 3.5], ["bookcase", 5.3]], "foes": [4.4], "lamps": [[3.0, 0.0]]},
	"Gym": {"w": 9.0, "h": 4.0, "t": "plaster", "f": [["treadmill", 1.0], ["weights", 4.0], ["bag", 7.4], ["window", 5.4]],
		"wd": [["bench", 3.2]], "foes": [6.6], "lamps": [[6.0, 1.1]]},
	"Guest room": {"w": 6.0, "h": 3.0, "t": "green", "f": [["window", 4.6], ["painting", 1.6]], "wd": [["bed", 2.6], ["nightstand", 4.0], ["chair", 5.2]], "lamps": [[3.0, 0.0]]},
	"Linen closet": {"w": 2.5, "h": 3.0, "t": "plaster", "f": [["shelves", 0.4, 1.7]], "lamps": [[1.25, 0.0]]},
	"Attic stairs": STAIRS,
	# ---- attic
	"Attic": {"w": 16.0, "h": 3.4, "t": "attic", "s": [[2.0, 2.6, 3.0, 0.2], [7.0, 2.6, 3.0, 0.2], [12.0, 2.6, 3.0, 0.2]],
		"f": [["window", 9.4]], "wd": [["crate", 1.2], ["crate", 5.6], ["crate", 6.05], ["chair", 8.2], ["shelf", 11.0], ["crate", 14.4], ["table", 10.3]],
		"foes": [8.0, 13.0], "lamps": [[5.6, 0.6], [11.0, 0.6]]},
	"Attic loft": {"w": 8.0, "h": 3.4, "t": "attic", "s": [[3.0, 2.6, 2.5, 0.2]], "wd": [["crate", 1.4], ["crate", 1.85], ["wardrobe", 7.2], ["barrel", 6.0]],
		"foes": [5.0], "lamps": [[4.0, 0.6]]},
}

## Index of a room by name.
static func index(name: String) -> int:
	return ORDER.find(name)

## Door floor height (m above the room floor) on a side (-1 left, +1 right); NAN = no door.
static func door_y(i: int, side: int) -> float:
	if (side < 0 and i == 0) or (side > 0 and i == ORDER.size() - 1):
		return NAN
	return STOREY if side > 0 and ROOMS[ORDER[i]].has("ramp") else 0.0
