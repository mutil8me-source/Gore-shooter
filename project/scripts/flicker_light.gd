extends PointLight2D
## Faulty fluorescent tube: mostly on, with random stutters and dropouts.

var base_energy := 1.0
var _t := 0.0
var _next := 1.0

func _ready() -> void:
	base_energy = energy

func _process(delta: float) -> void:
	_t += delta
	if _t > _next:
		_t = 0.0
		_next = randf_range(0.04, 0.3) if randf() < 0.35 else randf_range(0.6, 2.5)
		if randf() < 0.4:
			energy = base_energy * randf_range(0.0, 0.35)
		else:
			energy = base_energy * randf_range(0.9, 1.1)
