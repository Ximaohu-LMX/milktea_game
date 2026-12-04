extends RefCounted
## All gameplay transactions live here. Rendering never owns inventory or time.

const Rules = preload("res://scripts/core/crop_rules.gd")
const SaveCodec = preload("res://scripts/core/save_codec.gd")
const SAVE_VERSION = 2
const EPSILON = 0.00001

var config: Dictionary = Rules.load_config()
var state: Dictionary = {}
var rng = RandomNumberGenerator.new()


func _init(random_seed: int = -1) -> void:
	if random_seed < 0:
		rng.randomize()
	else:
		rng.seed = random_seed
	new_game()


func new_game() -> void:
	state = {
		"version": SAVE_VERSION,
		"money": int(config.economy.starting_money),
		"turn": 0,
		"time": 0.0,
		"scene": "farm",
		"player_x": 174.0,
		"facing": 1,
		"unlocked": int(config.world.initial_unlocked),
		"next_id": 1,
		"trees": [],
		"obstacles": config.obstacles.duplicate(true),
		"seeds": [],
		"fruits": [],
		"harvest_count": 0,
		"sales": 0,
		"discovered": [],
		"history": [],
		"turn_reports": []
	}
	for crop in config.crops:
		_add_stock_seed(crop, int(config.crops[crop].starter_count))


func export_snapshot() -> Dictionary:
	var snapshot = state.duplicate(true)
	# Preserve all 64 bits; JSON numbers would round RNG state.
	snapshot.rng_state = str(rng.state)
	snapshot.rng_seed = str(rng.seed)
	return snapshot


func import_snapshot(value: Variant) -> bool:
	if not SaveCodec.validate(value, config):
		return false
	state = value.duplicate(true)
	rng.seed = int(state.rng_seed)
	rng.state = int(state.rng_state)
	state.erase("rng_state")
	state.erase("rng_seed")
	ensure_recovery_seed()
	return true


func targets() -> Array:
	var result: Array = []
	if state.scene == "shop":
		result.append(
			{
				"id": "exit",
				"kind": "exit",
				"x": config.world.shop_exit_x,
				"label": "返回农田",
				"action": "返回"
			}
		)
		for crop in config.crops:
			var data = crop_data(crop)
			result.append(
				{
					"id": crop,
					"kind": "shelf",
					"x": data.shelf_x,
					"label": data.name + "种子 · %d 金币" % int(data.seed_price),
					"action": "购买"
				}
			)
		result.append(
			{
				"id": "sell",
				"kind": "sell",
				"x": config.world.sell_x,
				"label": "水果收购筐",
				"action": "出售"
			}
		)
		return result
	for tree in state.trees:
		result.append(
			{
				"id": tree.id,
				"kind": "tree",
				"x": anchor(tree.start, tree.cells),
				"label": crop_data(tree.crop).name + " · " + phase_name(tree.phase),
				"action": "收获" if tree.phase == "ready" else "查看"
			}
		)
	for obstacle in state.obstacles:
		if int(obstacle.start) + int(obstacle.cells) <= int(state.unlocked):
			result.append(
				{
					"id": obstacle.id,
					"kind": "obstacle",
					"x": anchor(obstacle.start, obstacle.cells),
					"label": obstacle.name + (" · 清理中" if obstacle.working else ""),
					"action": "查看" if obstacle.working else "清理"
				}
			)
	if int(state.unlocked) < int(config.world.cells):
		result.append(
			{
				"id": "expand",
				"kind": "expand",
				"x":
				float(config.world.grid_x) + int(state.unlocked) * float(config.world.cell_width),
				"label": "未解锁土地",
				"action": "扩地"
			}
		)
	result.append(
		{
			"id": "exit",
			"kind": "exit",
			"x": config.world.farm_exit_x,
			"label": "前往种子商店",
			"action": "进入"
		}
	)
	return result


func phase_name(phase: String) -> String:
	return {"sapling": "幼树", "flower": "花期", "fruit": "果实生长", "ready": "成熟待收"}.get(phase, phase)


func crop_data(crop: String) -> Dictionary:
	return config.crops[crop]


func find_item(collection: String, id: String) -> Dictionary:
	for item in state[collection]:
		if item.id == id:
			return item
	return {}


func anchor(start: int, cells: int) -> float:
	return float(config.world.grid_x) + (start + cells * .5) * float(config.world.cell_width)


func near(x: float) -> bool:
	return absf(float(state.player_x) - x) <= float(config.world.interaction_range)


func set_position(x: float, facing: int) -> void:
	state.player_x = clampf(x, config.world.walk_min, config.world.walk_max)
	state.facing = -1 if facing < 0 else 1


func placement_error(seed_id: String, start: int) -> String:
	if state.scene != "farm":
		return "请返回农田播种"
	var seed = find_item("seeds", seed_id)
	if seed.is_empty() or int(seed.count) <= 0:
		return "这批种子已用完"
	var cells = int(crop_data(seed.crop).cells)
	if start < 0 or start + cells > int(config.world.cells):
		return "整棵树的占地超出农田边界"
	if start + cells > int(state.unlocked):
		return "占地包含尚未解锁的土地"
	if not near(anchor(start, cells)):
		return "请走近准备种植的位置"
	for collection in [state.trees, state.obstacles]:
		for item in collection:
			if start < int(item.start) + int(item.cells) and start + cells > int(item.start):
				return "占地被树木或障碍物占用"
	return ""


func plant(seed_id: String, start: int) -> Dictionary:
	var error = placement_error(seed_id, start)
	if not error.is_empty():
		return _fail(error)
	var seed = find_item("seeds", seed_id)
	var id = _next_id("tree")
	state.trees.append(
		{
			"id": id,
			"crop": seed.crop,
			"strain": seed.strain,
			"start": start,
			"cells": int(crop_data(seed.crop).cells),
			"genes": seed.genes.duplicate(true),
			"parents": seed.parents.duplicate(true),
			"generation": int(seed.generation),
			"mutation": seed.mutation.duplicate(true),
			"phase": "sapling",
			"progress": 0.0,
			"cycle": 1,
			"pollen": {},
			"batch": {},
			"planted_at": state.time
		}
	)
	seed.count = int(seed.count) - 1
	if seed.count == 0:
		state.seeds.erase(seed)
	return _ok("已种下%s，推进回合让幼树成长" % crop_data(seed.crop).name)


func clear_obstacle(id: String) -> Dictionary:
	var item = find_item("obstacles", id)
	if state.scene != "farm" or item.is_empty():
		return _fail("障碍物已不存在")
	if not near(anchor(int(item.start), int(item.cells))):
		return _fail("请靠近障碍物")
	if int(item.start) + int(item.cells) > int(state.unlocked):
		return _fail("先解锁这片土地")
	if item.working:
		return _fail("清理中，还需 %d 回合" % int(item.remaining))
	var active = 0
	for obstacle in state.obstacles:
		if obstacle.working:
			active += 1
	if active >= int(config.economy.clearing_slots):
		return _fail("清理名额已满，请先推进回合")
	item.working = true
	return _ok("已安排清理%s，可离开并推进回合" % item.name)


func expand_land() -> Dictionary:
	var x = float(config.world.grid_x) + int(state.unlocked) * float(config.world.cell_width)
	if state.scene != "farm" or not near(x):
		return _fail("请靠近未解锁土地的界标")
	if int(state.unlocked) >= int(config.world.cells):
		return _fail("本屏土地已全部解锁")
	if int(state.money) < int(config.world.expansion_price):
		return _fail("金币不足")
	state.money = int(state.money) - int(config.world.expansion_price)
	state.unlocked = mini(
		int(config.world.cells), int(state.unlocked) + int(config.world.expansion_cells)
	)
	return _ok("土地已解锁，清理后即可种植")


func buy(crop: String, quantity: int) -> Dictionary:
	if not config.crops.has(crop) or quantity < 1 or quantity > int(config.economy.max_purchase):
		return _fail("购买数量无效")
	var data = crop_data(crop)
	if state.scene != "shop" or not near(float(data.shelf_x)):
		return _fail("请靠近对应的种子货架")
	var cost = quantity * int(data.seed_price)
	if int(state.money) < cost:
		return _fail("金币不足")
	state.money = int(state.money) - cost
	_add_stock_seed(crop, quantity)
	return _ok("购入%s种子 ×%d，花费 %d 金币" % [data.name, quantity, cost])


func sell(batch_id: String, quantity: int) -> Dictionary:
	if state.scene != "shop" or not near(float(config.world.sell_x)):
		return _fail("请靠近商店收购筐")
	var item = find_item("fruits", batch_id)
	if item.is_empty() or quantity < 1 or quantity > int(item.count):
		return _fail("出售数量无效")
	var income = quantity * int(item.price)
	item.count = int(item.count) - quantity
	state.money = int(state.money) + income
	state.sales = int(state.sales) + income
	if item.count == 0:
		state.fruits.erase(item)
	return _ok("出售水果 ×%d，获得 %d 金币" % [quantity, income])


func sell_all() -> Dictionary:
	if state.scene != "shop" or not near(float(config.world.sell_x)):
		return _fail("请靠近商店收购筐")
	var income = total_fruit_value()
	if income == 0:
		return _fail("背包中没有可出售的水果")
	state.fruits.clear()
	state.money = int(state.money) + income
	state.sales = int(state.sales) + income
	return _ok("出售背包中全部水果，获得 %d 金币" % income)


func total_fruit_value() -> int:
	var total = 0
	for item in state.fruits:
		total += int(item.count) * int(item.price)
	return total


func harvest(id: String) -> Dictionary:
	var tree = _near_tree(id)
	if tree.is_empty() or tree.phase != "ready" or tree.batch.is_empty():
		return _fail("请靠近成熟待收的树")
	var batch: Dictionary = tree.batch
	var data = crop_data(tree.crop)
	state.fruits.append(
		{
			"id": batch.id,
			"crop": tree.crop,
			"count": int(batch.fruit.count),
			"price": int(batch.price),
			"traits": batch.fruit.duplicate(true),
			"mother": tree.id,
			"cycle": int(tree.cycle)
		}
	)
	state.seeds.append(
		{
			"id": batch.id,
			"crop": tree.crop,
			"strain": "%s·第%d代" % [data.strain, int(tree.generation) + 1],
			"count": int(batch.fruit.seed_count),
			"genes": batch.child.genes.duplicate(true),
			"mutation": batch.child.mutation.duplicate(true),
			"generation": int(tree.generation) + 1,
			"parents": [tree.id, batch.father.id]
		}
	)
	var record = batch.duplicate(true)
	record.harvested_at = state.time
	record.claimed = true
	state.history.append(record)
	if state.history.size() > 40:
		state.history.pop_front()
	if not state.discovered.has(tree.crop):
		state.discovered.append(tree.crop)
	state.harvest_count = int(state.harvest_count) + 1
	tree.phase = "flower"
	tree.progress = 0.0
	tree.cycle = int(tree.cycle) + 1
	tree.pollen = {}
	tree.batch = {}
	return _ok(
		(
			"收获%s ×%d、种子 ×%d；母树开始下一花期"
			% [data.name, int(batch.fruit.count), int(batch.fruit.seed_count)]
		)
	)


func chop(id: String) -> Dictionary:
	var tree = _near_tree(id)
	if tree.is_empty():
		return _fail("请靠近要砍除的树")
	state.trees.erase(tree)
	var rescued = ensure_recovery_seed()
	return _ok("树木已移除，占地已释放" + ("；已补发一份苹果种子" if rescued else ""))


func ensure_recovery_seed() -> bool:
	var cheapest = 2147483647
	for crop in config.crops.values():
		cheapest = mini(cheapest, int(crop.seed_price))
	if (
		state.trees.is_empty()
		and state.seeds.is_empty()
		and state.fruits.is_empty()
		and int(state.money) < cheapest
	):
		_add_stock_seed("apple", 1)
		return true
	return false


func change_scene() -> Dictionary:
	var exit_x = float(
		config.world.farm_exit_x if state.scene == "farm" else config.world.shop_exit_x
	)
	if not near(exit_x):
		return _fail("请靠近场景出口")
	if state.scene == "farm":
		state.scene = "shop"
		state.player_x = 134.0
		state.facing = 1
	else:
		state.scene = "farm"
		state.player_x = 870.0
		state.facing = -1
	return _ok("已进入商店" if state.scene == "shop" else "已返回农田")


func advance_turn() -> Dictionary:
	if state.scene != "farm":
		return _fail("请回农田推进回合")
	var remaining = 1.0
	var report: Array = []
	while remaining > EPSILON:
		var step = remaining
		for tree in state.trees:
			if tree.phase != "ready":
				step = minf(step, _duration(tree) - float(tree.progress))
		# All donors are sampled before any simultaneous phase transitions.
		_accumulate_pollen(step)
		state.time = float(state.time) + step
		remaining -= step
		for tree in state.trees:
			if tree.phase != "ready":
				tree.progress = float(tree.progress) + step
		for tree in state.trees:
			if tree.phase == "ready" or float(tree.progress) + EPSILON < _duration(tree):
				continue
			tree.progress = 0.0
			var label = "%s %s" % [crop_data(tree.crop).name, tree.id]
			match tree.phase:
				"sapling":
					tree.phase = "flower"
					report.append(label + " 进入花期")
				"flower":
					_lock_batch(tree)
					tree.phase = "fruit"
					report.append(label + " 完成授粉（父本：%s）" % tree.batch.father.id)
				"fruit":
					tree.phase = "ready"
					tree.batch.matured_at = state.time
					report.append(label + " 已成熟，请走近收获")
	for obstacle in state.obstacles.duplicate():
		if obstacle.working:
			obstacle.remaining = int(obstacle.remaining) - 1
			if obstacle.remaining <= 0:
				report.append("%s已清理完成" % obstacle.name)
				state.obstacles.erase(obstacle)
	state.turn = int(state.turn) + 1
	if report.is_empty():
		report.append("生长与清理进度已推进；成熟水果等待主动收获。")
	state.turn_reports.append({"turn": state.turn, "lines": report.duplicate()})
	if state.turn_reports.size() > 20:
		state.turn_reports.pop_front()
	return {"ok": true, "message": "第 %d 回合结束" % int(state.turn), "report": report}


func _duration(tree: Dictionary) -> float:
	return float(crop_data(tree.crop)[tree.phase + "_time"])


func _accumulate_pollen(step: float) -> void:
	var radius = float(config.world.pollination_radius_cells) * float(config.world.cell_width)
	for mother in state.trees:
		if mother.phase != "flower":
			continue
		for father in state.trees:
			if father.phase != "flower" or father.crop != mother.crop:
				continue
			if (
				absf(anchor(mother.start, mother.cells) - anchor(father.start, father.cells))
				> radius
			):
				continue
			if not mother.pollen.has(father.id):
				mother.pollen[father.id] = {
					"weight": 0.0,
					"id": father.id,
					"crop": father.crop,
					"strain": father.strain,
					"genes": father.genes.duplicate(true)
				}
			mother.pollen[father.id].weight += step


func _lock_batch(tree: Dictionary) -> void:
	var total = 0.0
	for source in tree.pollen.values():
		total += float(source.weight)
	var roll = rng.randf() * total
	var father: Dictionary = tree.pollen[tree.id]
	for source in tree.pollen.values():
		roll -= float(source.weight)
		if roll <= 0.0:
			father = source
			break
	var fruit = Rules.express(tree.genes, config.environment)
	tree.batch = {
		"id": "%s_cycle_%d" % [tree.id, int(tree.cycle)],
		"mother": tree.id,
		"mother_genes": tree.genes.duplicate(true),
		"father": father.duplicate(true),
		"pollen": tree.pollen.duplicate(true),
		"fruit": fruit,
		"child":
		Rules.inherit_genes(tree.genes, father.genes, rng, float(config.economy.mutation_chance)),
		"environment": config.environment.duplicate(true),
		"pollinated_at": state.time,
		"price": int(crop_data(tree.crop).fruit_price) + floori(float(fruit.sweet) / 25.0)
	}


func _near_tree(id: String) -> Dictionary:
	var tree = find_item("trees", id)
	if state.scene != "farm" or tree.is_empty():
		return {}
	return tree if near(anchor(tree.start, tree.cells)) else {}


func _add_stock_seed(crop: String, count: int) -> void:
	if count <= 0:
		return
	var id = "stock_" + crop
	var existing = find_item("seeds", id)
	if not existing.is_empty():
		existing.count = int(existing.count) + count
		return
	var data = crop_data(crop)
	state.seeds.append(
		{
			"id": id,
			"crop": crop,
			"strain": data.strain,
			"count": count,
			"genes": data.genes.duplicate(true),
			"parents": [],
			"generation": 0,
			"mutation": {}
		}
	)


func _next_id(prefix: String) -> String:
	var result = "%s_%d" % [prefix, int(state.next_id)]
	state.next_id = int(state.next_id) + 1
	return result


func _ok(message: String) -> Dictionary:
	return {"ok": true, "message": message}


func _fail(message: String) -> Dictionary:
	return {"ok": false, "message": message}
