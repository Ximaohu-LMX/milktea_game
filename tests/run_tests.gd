extends SceneTree
## Run: godot --headless --path . --script tests/run_tests.gd -- --test-mode
## The test-mode flag disables all user save I/O, including in the scene smoke test.

const FarmModel = preload("res://scripts/core/farm_model.gd")
const Rules = preload("res://scripts/core/crop_rules.gd")

var failures: Array[String] = []
var assertions = 0


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--test-mode"):
		printerr("Use -- --test-mode to isolate tests from user saves")
		quit(2)
		return
	call_deferred("_run")


func _run() -> void:
	_placement_and_range()
	_growth_and_harvest()
	_pollination()
	_genetics_and_environment()
	_shop_and_clearing()
	_save_round_trip()
	_recovery()
	await _scene_smoke()
	for failure in failures:
		printerr("FAIL: " + failure)
	print("%d assertions; %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures.append(message)


func _plant(model, crop: String, start: int) -> Dictionary:
	model.set_position(model.anchor(start, int(model.crop_data(crop).cells)), 1)
	var result: Dictionary = model.plant("stock_" + crop, start)
	_expect(result.ok, "test setup can plant " + crop)
	return model.state.trees.back() if result.ok else {}


func _unchanged(model, before: String, result: Dictionary, label: String) -> void:
	_expect(not result.ok, label + " is rejected")
	_expect(JSON.stringify(model.export_snapshot()) == before, label + " has no side effects")


func _placement_and_range() -> void:
	var model = FarmModel.new(11)
	var before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.plant("stock_apple", 20), "remote planting")
	_unchanged(model, before, model.plant("stock_apple", -1), "out-of-bounds planting")
	model.set_position(model.anchor(24, 4), 1)
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.plant("stock_apple", 24), "locked planting")
	model.set_position(model.anchor(6, 4), 1)
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.plant("stock_apple", 6), "partial obstacle overlap")
	var tree = _plant(model, "apple", 0)
	model.set_position(model.anchor(2, 4), 1)
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.plant("stock_peach", 2), "partial tree overlap")
	_expect(tree.cells == 4, "full footprint reserved while a sapling")
	_expect(model.state.turn == 0 and model.state.time == 0, "walking and planting cost no time")
	_expect(model.find_item("seeds", "stock_apple").count == 1, "one planting consumes one seed")
	model.set_position(model.config.world.farm_exit_x, 1)
	_expect(model.change_scene().ok and model.state.scene == "shop", "farm exit opens shop")
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.advance_turn(), "shop time advancement")
	_unchanged(model, before, model.harvest(tree.id), "remote harvest from shop")


func _growth_and_harvest() -> void:
	var model = FarmModel.new(12)
	var tree = _plant(model, "apple", 0)
	var genes = tree.genes.duplicate(true)
	model.advance_turn()
	_expect(tree.phase == "flower", "first turn grows sapling into flowering tree")
	model.advance_turn()
	_expect(tree.phase == "ready", "half-turn apple flower and fruit phases fit in a turn")
	_expect(tree.batch.fruit.count == 8, "fruit count uses mother and environment")
	var batch_before = JSON.stringify(tree.batch)
	model.advance_turn()
	model.advance_turn()
	_expect(JSON.stringify(tree.batch) == batch_before, "ripe fruit is stable while waiting")
	_expect(model.state.fruits.is_empty(), "advancing does not auto-harvest")
	_expect(model.harvest(tree.id).ok, "nearby ripe tree can be harvested")
	_expect(
		tree.phase == "flower" and tree.cycle == 2, "harvest keeps mother and starts next cycle"
	)
	_expect(model.state.time == 4.0, "harvest consumes zero time")
	_expect(tree.genes == genes, "mother genes survive harvest")
	_expect(model.state.history[0].harvested_at == 4.0, "actual harvest time is recorded")
	var before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.harvest(tree.id), "double harvest")
	var seed: Dictionary = model.find_item("seeds", "tree_1_cycle_1")
	_expect(
		seed.count == 2 and seed.parents == [tree.id, tree.id],
		"selfed batch identity and seed count"
	)
	model.set_position(model.anchor(4, 4), 1)
	_expect(model.plant(seed.id, 4).ok, "offspring can be replanted")
	_expect(model.state.trees[1].generation == 1, "offspring generation persists")
	model.advance_turn()
	_expect(
		tree.phase == "ready" and model.state.trees[1].phase == "flower",
		"next crop and offspring advance together"
	)


func _pollination() -> void:
	var model = FarmModel.new(13)
	var first = _plant(model, "apple", 0)
	var second = _plant(model, "apple", 4)
	model.advance_turn()
	model.advance_turn()
	_expect(first.batch.pollen.size() == 2, "simultaneous flowering neighbors both contribute")
	_expect(first.batch.pollen[first.id].weight == .5, "self pollen gets half a turn")
	_expect(first.batch.pollen[second.id].weight == .5, "neighbor pollen gets equal overlap")
	_expect(
		second.batch.pollen[first.id].weight == .5, "phase transition order does not erase pollen"
	)
	var isolated = FarmModel.new(14)
	var apple = _plant(isolated, "apple", 0)
	_plant(isolated, "peach", 4)
	var far = _plant(isolated, "apple", 20)
	isolated.advance_turn()
	isolated.advance_turn()
	_expect(
		apple.batch.pollen.size() == 1 and far.batch.pollen.size() == 1,
		"other species and distant trees do not pollinate"
	)
	# Apple contributes to a peach neither before nor after its earlier phase boundary.
	var peach: Dictionary = isolated.state.trees[1]
	_expect(peach.batch.pollen.size() == 1, "longer flower phase keeps only compatible pollen")
	_expect(peach.phase == "fruit", "peach needs another turn to ripen")
	isolated.advance_turn()
	_expect(peach.phase == "ready", "peach matures on its third turn from seed")


func _genetics_and_environment() -> void:
	var model = FarmModel.new(15)
	var genes: Dictionary = model.crop_data("apple").genes.duplicate(true)
	var original = genes.duplicate(true)
	var fruit = Rules.express(genes, model.config.environment)
	_expect(
		fruit.acid == 30 and fruit.sweet == 72 and fruit.weight == 127,
		"environment formulas use final rounding"
	)
	var severe = model.config.environment.duplicate(true)
	severe.dry = 10
	var stressed = Rules.express(genes, severe)
	_expect(stressed.weight < fruit.weight and genes == original, "stress changes fruit, not genes")
	var homozygous = genes.duplicate(true)
	for trait in homozygous:
		homozygous[trait] = [2, 2]
	var child = Rules.inherit_genes(homozygous, homozygous, model.rng, 0.0)
	_expect(
		child.genes == homozygous and child.mutation.is_empty(),
		"homozygous selfing stays stable without mutation"
	)
	child = Rules.inherit_genes(homozygous, homozygous, model.rng, 1.0)
	var changes = 0
	for trait in child.genes:
		for allele in child.genes[trait]:
			changes += absi(int(allele) - 2)
	_expect(
		changes == 1 and not child.mutation.is_empty(), "mutation changes exactly one allele by one"
	)
	_expect(homozygous.acid == [2, 2], "mutation never modifies a parent")
	var counts = [0, 0, 0]
	for _index in range(4000):
		var inherited = Rules.inherit_genes({"test": [1, 2]}, {"test": [1, 2]}, model.rng, 0.0)
		counts[int(inherited.genes.test[0]) + int(inherited.genes.test[1]) - 2] += 1
	_expect(
		counts[0] > 800 and counts[0] < 1200 and counts[1] > 1700 and counts[1] < 2300,
		"heterozygous selfing segregates about 1:2:1"
	)


func _shop_and_clearing() -> void:
	var model = FarmModel.new(16)
	model.set_position(model.anchor(8, 2), 1)
	_expect(model.clear_obstacle("weed_1").ok, "can schedule nearby clearing")
	_expect(model.state.turn == 0, "scheduling does not advance time")
	var before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.clear_obstacle("weed_1"), "duplicate clearing job")
	model.set_position(model.anchor(15, 3), 1)
	_expect(model.clear_obstacle("rock_1").ok, "second clearing slot works")
	model.set_position(model.config.world.farm_exit_x, 1)
	model.change_scene()
	model.set_position(model.crop_data("apple").shelf_x, 1)
	_expect(
		model.buy("apple", 2).ok and model.state.money == 60,
		"shop purchases exact quantity and cost"
	)
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.buy("apple", -1), "negative purchase")
	_unchanged(model, before, model.buy("apple", 20), "unaffordable purchase")
	_unchanged(model, before, model.buy("peach", 1), "remote shelf purchase")
	model.set_position(model.config.world.shop_exit_x, -1)
	model.change_scene()
	model.advance_turn()
	_expect(
		model.find_item("obstacles", "weed_1").is_empty(), "clearing continues after visiting shop"
	)
	_expect(model.find_item("obstacles", "rock_1").remaining == 1, "rock needs two turns")
	model.advance_turn()
	_expect(model.find_item("obstacles", "rock_1").is_empty(), "second turn clears rock")
	var tree = _plant(model, "apple", 0)
	model.advance_turn()
	model.advance_turn()
	model.harvest(tree.id)
	var fruit: Dictionary = model.state.fruits[0]
	before = JSON.stringify(model.export_snapshot())
	_unchanged(model, before, model.sell(fruit.id, 1), "remote sale from farm")
	model.set_position(model.config.world.farm_exit_x, 1)
	model.change_scene()
	model.set_position(model.config.world.sell_x, 1)
	var money = int(model.state.money)
	var price = int(fruit.price)
	_expect(
		model.sell(fruit.id, 2).ok and model.state.money == money + price * 2, "partial batch sale"
	)
	var seeds_before = JSON.stringify(model.state.seeds)
	_expect(
		model.sell_all().ok and model.state.fruits.is_empty(), "sell all empties fruit inventory"
	)
	_expect(JSON.stringify(model.state.seeds) == seeds_before, "sell all never sells seeds")
	model.set_position(model.config.world.shop_exit_x, -1)
	model.change_scene()
	model.set_position(
		model.config.world.grid_x + model.state.unlocked * model.config.world.cell_width, 1
	)
	_expect(
		model.expand_land().ok and model.state.unlocked == 32,
		"land expansion unlocks a contiguous segment"
	)
	_expect(
		not model.find_item("obstacles", "rock_2").is_empty(),
		"expansion does not clear obstacles for free"
	)


func _save_round_trip() -> void:
	var model = FarmModel.new(17)
	var tree = _plant(model, "apple", 0)
	model.advance_turn()
	var restored = FarmModel.new(999)
	var snapshot = JSON.parse_string(JSON.stringify(model.export_snapshot()))
	_expect(restored.import_snapshot(snapshot), "JSON save round-trip is valid")
	model.advance_turn()
	restored.advance_turn()
	_expect(
		model.state.trees[0].batch.child == restored.state.trees[0].batch.child,
		"RNG state survives save without JSON rounding"
	)
	_expect(restored.state.trees[0].phase == "ready", "growth phase resumes correctly")
	var mature_save = JSON.parse_string(JSON.stringify(model.export_snapshot()))
	_expect(restored.import_snapshot(mature_save), "mature locked batch can be loaded")
	_expect(restored.harvest(tree.id).ok, "loaded ripe batch can be harvested once")
	var harvested_save = JSON.parse_string(JSON.stringify(restored.export_snapshot()))
	_expect(
		model.import_snapshot(harvested_save), "harvested state and batch inventories can be loaded"
	)
	_expect(not model.harvest(tree.id).ok, "loading cannot reclaim an already harvested batch")
	var invalid = harvested_save.duplicate(true)
	invalid.trees[0].genes.acid = [99, 1]
	var before = JSON.stringify(model.export_snapshot())
	_expect(not model.import_snapshot(invalid), "damaged genotype save rejected")
	_expect(JSON.stringify(model.export_snapshot()) == before, "failed load is atomic")
	invalid = harvested_save.duplicate(true)
	invalid.trees.append(invalid.trees[0].duplicate(true))
	_expect(not model.import_snapshot(invalid), "overlapping duplicate tree save rejected")
	invalid = harvested_save.duplicate(true)
	invalid.version = 1
	_expect(not model.import_snapshot(invalid), "old schema rejected without migration")


func _recovery() -> void:
	var model = FarmModel.new(18)
	model.state.seeds.clear()
	model.state.money = 0
	_expect(model.ensure_recovery_seed(), "destitute player receives one recovery seed")
	_expect(
		not model.ensure_recovery_seed() and model.state.seeds[0].count == 1,
		"recovery cannot duplicate starter seeds"
	)


func _scene_smoke() -> void:
	var manager = root.get_node_or_null("GameManager")
	_expect(manager != null, "project autoload is present")
	if manager == null:
		return
	manager.model = FarmModel.new(19)
	_expect(not manager.persistence_enabled, "scene test cannot write player saves")
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await physics_frame
	_expect(scene.world.location == "farm", "main scene starts in farm")
	_expect(
		scene.player.sprite.sprite_frames.get_frame_count("walk") == 9,
		"nine animation frames loaded"
	)
	_expect(scene.hud.buttons.advance.visible, "farm exposes advance button")
	scene._on_action("inventory")
	_expect(scene.hud.is_modal_open() and scene.player.blocked, "inventory blocks player movement")
	scene.hud.close_panel()
	manager.model.set_position(manager.model.config.world.farm_exit_x, 1)
	scene._perform(manager.model.change_scene())
	await process_frame
	_expect(scene.world.location == "shop", "scene switch instantiates shop")
	_expect(not scene.hud.buttons.advance.visible, "shop hides advance button")
	_expect(manager.model.state.turn == 0, "UI and scene switch do not advance time")
	scene.queue_free()
	await process_frame
