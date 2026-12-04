extends RefCounted
## Validate persisted state before replacing the current model.

const Rules = preload("res://scripts/core/crop_rules.gd")


static func validate(value: Variant, config: Dictionary) -> bool:
	if not value is Dictionary:
		return false
	if value.get("version") != 2 or value.get("scene") not in ["farm", "shop"]:
		return false
	for key in ["money", "turn", "next_id", "harvest_count", "sales"]:
		if not _integer(value.get(key), 0, 1000000000):
			return false
	if not _integer(value.get("unlocked"), config.world.initial_unlocked, config.world.cells):
		return false
	if not _number(value.get("time"), 0, 1000000000) or value.time != value.turn:
		return false
	if not _number(value.get("player_x"), config.world.walk_min, config.world.walk_max):
		return false
	if value.get("facing") not in [-1, 1]:
		return false
	if not value.get("rng_state") is String or not value.rng_state.is_valid_int():
		return false
	if not value.get("rng_seed") is String or not value.rng_seed.is_valid_int():
		return false
	for key in ["trees", "obstacles", "seeds", "fruits", "history", "discovered", "turn_reports"]:
		if not value.get(key) is Array:
			return false
	var occupied: Dictionary = {}
	var ids: Dictionary = {}
	for tree in value.trees:
		if not _seed(tree, config) or not _footprint(tree, value.unlocked, occupied):
			return false
		if tree.cells != config.crops[tree.crop].cells or ids.has(tree.id):
			return false
		ids[tree.id] = true
		if not tree.id.begins_with("tree_") or not tree.id.trim_prefix("tree_").is_valid_int():
			return false
		if int(tree.id.trim_prefix("tree_")) >= int(value.next_id):
			return false
		if tree.get("phase") not in ["sapling", "flower", "fruit", "ready"]:
			return false
		if not _integer(tree.get("cycle"), 1, 1000000000):
			return false
		if not _number(tree.get("planted_at"), 0, value.time):
			return false
		var duration = (
			1.0 if tree.phase == "ready" else float(config.crops[tree.crop][tree.phase + "_time"])
		)
		if not _number(tree.get("progress"), 0, duration) or float(tree.progress) >= duration:
			return false
		if not tree.get("pollen") is Dictionary or not tree.get("batch") is Dictionary:
			return false
		for source in tree.pollen.values():
			if not _source(source, config) or source.crop != tree.crop:
				return false
		if tree.phase in ["fruit", "ready"]:
			if not _batch(tree.batch, config):
				return false
		elif not tree.batch.is_empty():
			return false
		if tree.phase == "flower" and float(tree.progress) > 0 and not tree.pollen.has(tree.id):
			return false
	var jobs = 0
	for obstacle in value.obstacles:
		if not obstacle is Dictionary or not _footprint(obstacle, config.world.cells, occupied):
			return false
		if not obstacle.get("id") is String or ids.has(obstacle.id):
			return false
		ids[obstacle.id] = true
		if obstacle.get("kind") not in ["weed", "rock"] or not obstacle.get("name") is String:
			return false
		if not obstacle.get("working") is bool or not _integer(obstacle.get("remaining"), 1, 2):
			return false
		if obstacle.working:
			jobs += 1
			if int(obstacle.start) + int(obstacle.cells) > int(value.unlocked):
				return false
	if jobs > int(config.economy.clearing_slots):
		return false
	for key in ["seeds", "fruits"]:
		ids = {}
		for item in value[key]:
			if not item is Dictionary or not item.get("id") is String or ids.has(item.id):
				return false
			ids[item.id] = true
			if not _integer(item.get("count"), 1, 1000000000):
				return false
			if key == "seeds":
				if not _seed(item, config):
					return false
			else:
				if (
					not config.crops.has(item.get("crop"))
					or not _integer(item.get("price"), 1, 1000000)
				):
					return false
				if not _fruit_traits(item.get("traits")):
					return false
	for record in value.history:
		if not _batch(record, config) or not _number(record.get("harvested_at"), 0, value.time):
			return false
	for crop in value.discovered:
		if not config.crops.has(crop):
			return false
	for report in value.turn_reports:
		if not report is Dictionary or not _integer(report.get("turn"), 1, int(value.turn)):
			return false
		if not report.get("lines") is Array:
			return false
		for line in report.lines:
			if not line is String:
				return false
	return true


static func _seed(item: Variant, config: Dictionary) -> bool:
	if not item is Dictionary or not config.crops.has(item.get("crop")):
		return false
	for key in ["id", "strain"]:
		if not item.get(key) is String:
			return false
	return (
		Rules.valid_genes(item.get("genes"), config.traits)
		and _integer(item.get("generation"), 0, 1000000)
		and item.get("parents") is Array
		and item.get("mutation") is Dictionary
	)


static func _source(item: Variant, config: Dictionary) -> bool:
	if not item is Dictionary or not config.crops.has(item.get("crop")):
		return false
	return (
		item.get("id") is String
		and item.get("strain") is String
		and _number(item.get("weight"), 0, 1000000000)
		and Rules.valid_genes(item.get("genes"), config.traits)
	)


static func _batch(item: Variant, config: Dictionary) -> bool:
	if not item is Dictionary or not item.get("id") is String:
		return false
	if not _source(item.get("father"), config) or not _fruit_traits(item.get("fruit")):
		return false
	if not _integer(item.get("price"), 1, 1000000) or not item.get("child") is Dictionary:
		return false
	if not Rules.valid_genes(item.child.get("genes"), config.traits):
		return false
	if not item.child.get("mutation") is Dictionary or not item.get("pollen") is Dictionary:
		return false
	if not item.get("mother") is String or not _number(item.get("pollinated_at"), 0, 1000000000):
		return false
	for source in item.pollen.values():
		if not _source(source, config):
			return false
	return true


static func _fruit_traits(item: Variant) -> bool:
	if not item is Dictionary:
		return false
	for key in ["acid", "sweet", "bitter", "aroma", "weight", "count", "seed_count"]:
		if not _number(item.get(key), 0, 1000000):
			return false
	return _integer(item.count, 1, 1000000) and _integer(item.seed_count, 1, 1000000)


static func _footprint(item: Dictionary, limit: int, occupied: Dictionary) -> bool:
	if not _integer(item.get("start"), 0, limit) or not _integer(item.get("cells"), 1, limit):
		return false
	if int(item.start) + int(item.cells) > limit:
		return false
	for cell in range(int(item.start), int(item.start) + int(item.cells)):
		if occupied.has(cell):
			return false
		occupied[cell] = true
	return true


static func _number(value: Variant, lower: float, upper: float) -> bool:
	return (
		(value is int or value is float)
		and is_finite(float(value))
		and value >= lower
		and value <= upper
	)


static func _integer(value: Variant, lower: int, upper: int) -> bool:
	return _number(value, lower, upper) and value == int(value)
