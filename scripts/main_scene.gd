extends Node2D
## Coordinates scene, input and UI; transactions stay in the pure model.

const FarmScene = preload("res://scenes/farm/farm.tscn")
const ShopScene = preload("res://scenes/shop/shop.tscn")
const Hud = preload("res://scripts/ui/game_hud.gd")
const Rules = preload("res://scripts/core/crop_rules.gd")

var model
var hud
var world
var target: Dictionary = {}
var preview_seed = ""
var preview_start = 0
var preview: Dictionary = {}
var wait_for_release = false
var autosave_timer = 0.0
var last_saved_position = Vector2.INF
var last_player_x = 0.0
var last_facing = 1

@onready var stage: Node2D = $Stage
@onready var player = $Stage/Player


func _ready() -> void:
	_install_input()
	model = GameManager.model
	hud = Hud.new()
	$Interface.add_child(hud)
	hud.action_requested.connect(_on_action)
	hud.modal_changed.connect(_on_modal_changed)
	player.model = model
	player.restore_position()
	_load_location()
	GameManager.changed.connect(_refresh)
	GameManager.save_failed.connect(func(message): hud.toast(message))
	get_viewport().size_changed.connect(_layout)
	get_tree().auto_accept_quit = false
	_layout()
	_refresh()
	if not GameManager.startup_notice.is_empty():
		var body = hud.open_panel("存档提示")
		hud.add_text(body, GameManager.startup_notice)
	else:
		hud.toast("左右移动，走近杂草清理；选种播种后，点击推进让树木生长。")


func _process(delta: float) -> void:
	if model == null:
		return
	var keyboard_axis = Input.get_axis("move_left", "move_right")
	if wait_for_release:
		keyboard_axis = 0.0
		if not Input.is_action_pressed("move_left") and not Input.is_action_pressed("move_right"):
			wait_for_release = false
	var touch_axis = hud.movement_axis()
	# Two opposing inputs cancel, even when they come from different devices.
	player.direction = clampf(keyboard_axis + touch_axis, -1, 1)
	player.blocked = hud.is_modal_open()
	if not preview_seed.is_empty():
		if not is_equal_approx(player.position.x, last_player_x) or player.facing != last_facing:
			_preview_at_player()
		_update_preview()
	else:
		_update_target()
	last_player_x = player.position.x
	last_facing = player.facing
	if world.target != target or world.preview != preview:
		world.target = target
		world.preview = preview
		world.queue_redraw()
	hud.refresh(model, target, preview)
	autosave_timer += delta
	if autosave_timer >= 5.0:
		autosave_timer = 0.0
		var location_position = Vector2(
			model.state.player_x, 0 if model.state.scene == "farm" else 1
		)
		if location_position != last_saved_position and GameManager.save_game():
			last_saved_position = location_position


func _layout() -> void:
	stage.position = (get_viewport_rect().size - Vector2(960, 540)) * .5
	if world != null:
		world.queue_redraw()


func _load_location() -> void:
	if world != null:
		stage.remove_child(world)
		world.queue_free()
	world = FarmScene.instantiate() if model.state.scene == "farm" else ShopScene.instantiate()
	stage.add_child(world)
	stage.move_child(world, 0)
	world.configure(model, Hud.GAME_FONT)
	player.restore_position()
	target = {}
	preview_seed = ""
	preview = {}
	hud.clear_controls()
	wait_for_release = true


func _refresh() -> void:
	if world.location != model.state.scene:
		_load_location()
	if not preview_seed.is_empty() and model.find_item("seeds", preview_seed).is_empty():
		_cancel_preview()
	_update_target()
	world.queue_redraw()
	hud.refresh(model, target, preview)


func _update_target() -> void:
	var candidates: Array = model.targets()
	for candidate in candidates:
		if (
			candidate.id == target.get("id")
			and candidate.kind == target.get("kind")
			and model.near(candidate.x)
		):
			target = candidate
			return
	target = {}
	var best = INF
	for candidate in candidates:
		if not model.near(candidate.x):
			continue
		var offset = float(candidate.x) - player.position.x
		var score = absf(offset) + (1000.0 if offset * player.facing < -1 else 0.0)
		if score < best:
			best = score
			target = candidate


func _unhandled_input(event: InputEvent) -> void:
	if model == null:
		return
	if event.is_action_pressed("ui_cancel"):
		if hud.is_modal_open():
			hud.close_panel()
		else:
			_cancel_preview()
		get_viewport().set_input_as_handled()
		return
	if hud.is_modal_open() or event.is_echo():
		return
	for action in ["interact", "advance", "inventory", "plant"]:
		if event.is_action_pressed(action):
			_on_action(action)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventScreenTouch and event.pressed:
		_world_click(event.position - stage.position)
	elif (
		event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	):
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_world_click(event.position - stage.position)


func _world_click(point: Vector2) -> void:
	if point.y < 150 or point.y > 432:
		return
	if not preview_seed.is_empty():
		var seed: Dictionary = model.find_item("seeds", preview_seed)
		if seed.is_empty():
			_cancel_preview()
			return
		var cells = int(model.crop_data(seed.crop).cells)
		preview_start = floori(
			(
				(point.x - float(model.config.world.grid_x)) / float(model.config.world.cell_width)
				- cells * .5
			)
		)
		_update_preview()
		return
	var clicked: Dictionary = {}
	var distance = 58.0
	for candidate in model.targets():
		var candidate_distance = absf(point.x - float(candidate.x))
		if candidate_distance < distance:
			distance = candidate_distance
			clicked = candidate
	if not clicked.is_empty():
		if model.near(clicked.x):
			target = clicked
		else:
			hud.toast(clicked.label + "：请先靠近")


func _on_action(action: String) -> void:
	if hud.is_modal_open():
		return
	match action:
		"interact":
			_interact()
		"advance":
			if preview_seed.is_empty() and model.state.scene == "farm":
				var result: Dictionary = model.advance_turn()
				_perform(result)
				if result.ok:
					var body = hud.open_panel(result.message)
					for line in result.report:
						hud.add_text(body, "• " + line)
					hud.add_text(body, "生长已暂停。关闭报告后走近成熟树，主动收获本批。", 16)
		"plant":
			if model.state.scene == "farm":
				_open_seeds()
		"inventory":
			_open_inventory()
		"details":
			if target.get("kind") == "tree":
				_tree_details(target.id)
		"manual":
			_open_manual()
		"cancel":
			_cancel_preview()
		"save":
			if GameManager.save_game():
				hud.toast("已保存人物位置、库存和果园进度")


func _interact() -> void:
	if not preview_seed.is_empty():
		var result: Dictionary = model.plant(preview_seed, preview_start)
		if result.ok:
			_cancel_preview()
		_perform(result)
		return
	_update_target()
	if target.is_empty():
		if model.state.scene == "farm":
			_open_seeds()
		return
	var id: String = target.id
	match target.kind:
		"exit":
			_perform(model.change_scene())
		"tree":
			var tree: Dictionary = model.find_item("trees", id)
			if tree.phase == "ready":
				_perform(model.harvest(id))
			else:
				_tree_details(id)
		"obstacle":
			var item: Dictionary = model.find_item("obstacles", id)
			if item.working:
				hud.toast("清理中，还需 %d 回合；可以先做其他事情" % int(item.remaining))
			else:
				_confirm(
					"安排清理",
					(
						"清理%s需要 %d 回合，人物可以离开。全园最多同时进行 %d 项清理。"
						% [item.name, int(item.remaining), int(model.config.economy.clearing_slots)]
					),
					func(): _perform(model.clear_obstacle(id))
				)
		"expand":
			_confirm(
				"解锁土地",
				(
					"花费 %d 金币，解锁右侧 %d 格土地。现有石块仍需清理。"
					% [
						int(model.config.world.expansion_price),
						int(model.config.world.expansion_cells)
					]
				),
				func(): _perform(model.expand_land())
			)
		"shelf":
			_open_purchase(id)
		"sell":
			_open_sale()


func _perform(result: Dictionary) -> void:
	GameManager.commit_result(result)
	hud.toast(result.message)
	_refresh()


func _confirm(title: String, description: String, callback: Callable) -> void:
	var body = hud.open_panel(title)
	hud.add_text(body, description)
	hud.add_action(
		body,
		"确认",
		func():
			hud.close_panel()
			callback.call()
	)
	hud.add_action(body, "取消", hud.close_panel)


func _open_seeds() -> void:
	_cancel_preview()
	var body = hud.open_panel("选择种子")
	hud.add_text(body, "选种后可左右走动或点击附近地面调整位置；绿色占地条表示可播种。", 16)
	if model.state.seeds.is_empty():
		hud.add_text(body, "没有种子，请去商店购买或收获树上的成熟水果。")
	for seed in model.state.seeds:
		var data: Dictionary = model.crop_data(seed.crop)
		var caption = (
			"%s · %s ×%d  |  占 %d 格" % [data.name, seed.strain, int(seed.count), int(data.cells)]
		)
		hud.add_action(body, caption, _seed_details.bind(seed.id), data.seed_texture)


func _seed_details(id: String) -> void:
	var seed: Dictionary = model.find_item("seeds", id)
	if seed.is_empty():
		return
	var data: Dictionary = model.crop_data(seed.crop)
	var body = hud.open_panel(data.name + " · " + seed.strain)
	hud.add_text(
		body,
		(
			"批次：%s\n持有 %d 份 · 占地 %d 格\n双亲：%s"
			% [seed.id, int(seed.count), int(data.cells), str(seed.parents)]
		)
	)
	hud.add_text(body, _genes_text(seed.genes), 16)
	var traits = Rules.express(seed.genes, model.config.environment)
	hud.add_text(body, "平原水果预览：" + _fruit_text(traits), 16)
	if not seed.mutation.is_empty():
		hud.add_text(body, "本批突变：" + str(seed.mutation), 16)
	if model.state.scene == "farm":
		hud.add_action(body, "准备种植", _start_preview.bind(id))
	else:
		hud.add_text(body, "返回农田后可播种。")


func _start_preview(id: String) -> void:
	hud.close_panel()
	preview_seed = id
	target = {}
	_preview_at_player()
	_update_preview()


func _preview_at_player() -> void:
	var seed: Dictionary = model.find_item("seeds", preview_seed)
	if seed.is_empty():
		return
	var cells = int(model.crop_data(seed.crop).cells)
	preview_start = (
		floori(
			(
				(
					(player.position.x - float(model.config.world.grid_x))
					/ float(model.config.world.cell_width)
				)
				- cells * .5
			)
		)
		+ player.facing
	)


func _update_preview() -> void:
	var seed: Dictionary = model.find_item("seeds", preview_seed)
	if seed.is_empty():
		_cancel_preview()
		return
	var error: String = model.placement_error(preview_seed, preview_start)
	preview = {
		"start": preview_start,
		"cells": int(model.crop_data(seed.crop).cells),
		"valid": error.is_empty(),
		"message": "可播种 · 左右移动或点击地面调整" if error.is_empty() else error
	}


func _cancel_preview() -> void:
	preview_seed = ""
	preview = {}


func _tree_details(id: String) -> void:
	var tree: Dictionary = model.find_item("trees", id)
	if tree.is_empty():
		return
	var data: Dictionary = model.crop_data(tree.crop)
	var body = hud.open_panel(data.name + " · " + tree.id)
	hud.add_text(
		body,
		(
			"%s · %s · 第 %d 花果周期\n占 %d 格，已生长 %.1f 回合"
			% [
				tree.strain,
				model.phase_name(tree.phase),
				int(tree.cycle),
				int(tree.cells),
				float(tree.progress)
			]
		)
	)
	hud.add_text(body, _genes_text(tree.genes), 16)
	var fruit = (
		Rules.express(tree.genes, model.config.environment)
		if tree.batch.is_empty()
		else tree.batch.fruit
	)
	hud.add_text(body, "本地水果：" + _fruit_text(fruit), 16)
	if not tree.pollen.is_empty():
		var pollen_text = (
			"花粉累计（同种、花期重叠，半径 %d 格）：" % int(model.config.world.pollination_radius_cells)
		)
		for source in tree.pollen.values():
			pollen_text += "\n%s：%.1f" % [source.id, float(source.weight)]
		hud.add_text(body, pollen_text, 16)
	if not tree.batch.is_empty():
		hud.add_text(
			body,
			(
				"本批父本：%s%s\n批次：%s"
				% [
					tree.batch.father.id,
					"（自交）" if tree.batch.father.id == tree.id else "",
					tree.batch.id
				]
			),
			16
		)
	if tree.phase == "ready":
		hud.add_action(
			body,
			"收获本批",
			func():
				hud.close_panel()
				_perform(model.harvest(id))
		)
	hud.add_action(
		body,
		"砍除这棵树…",
		func():
			_confirm(
				"确认砍树",
				"将移除 %s，并失去树上尚未领取的水果与种子。库存仍保留；若这是该基因型唯一的活树，它也会消失。" % tree.id,
				func(): _perform(model.chop(id))
			)
	)


func _open_inventory() -> void:
	_cancel_preview()
	var body = hud.open_panel("背包 · 种子与水果")
	hud.add_text(body, "种子按批次保存。选择种子查看基因、双亲和本地水果预览。", 16)
	for seed in model.state.seeds:
		var data: Dictionary = model.crop_data(seed.crop)
		hud.add_action(
			body,
			"%s · %s ×%d" % [data.name, seed.strain, int(seed.count)],
			_seed_details.bind(seed.id),
			data.seed_texture
		)
	hud.add_text(body, "水果 · 共值 %d 金币（走到商店收购筐出售）" % model.total_fruit_value())
	for fruit in model.state.fruits:
		var data: Dictionary = model.crop_data(fruit.crop)
		hud.add_text(
			body,
			(
				"%s ×%d · 单价 %d\n%s\n%s"
				% [
					data.name,
					int(fruit.count),
					int(fruit.price),
					fruit.id,
					_fruit_text(fruit.traits)
				]
			),
			16
		)
	if model.state.fruits.is_empty():
		hud.add_text(body, "还没有已收获的水果。", 16)


func _open_purchase(crop: String) -> void:
	var data: Dictionary = model.crop_data(crop)
	var body = hud.open_panel("购买 " + data.name + "种子")
	hud.add_text(body, "%s · 单价 %d 金币\n基础品系，基因固定。" % [data.strain, int(data.seed_price)])
	hud.add_text(body, _genes_text(data.genes), 16)
	var quantity = _quantity(body, int(model.config.economy.max_purchase))
	var summary = hud.add_text(body, "")
	var purchase = hud.add_action(
		body,
		"确认购买",
		func():
			hud.close_panel()
			_perform(model.buy(crop, int(quantity.value)))
	)
	var update = func(_value):
		var cost = int(quantity.value) * int(data.seed_price)
		summary.text = "共 %d 金币，购买后余额 %d" % [cost, int(model.state.money) - cost]
		purchase.disabled = int(model.state.money) < cost
	quantity.value_changed.connect(update)
	update.call(quantity.value)


func _open_sale() -> void:
	var body = hud.open_panel("水果收购筐")
	hud.add_text(body, "只出售背包中的水果。种子和树上的待收果实不会被卖出。", 16)
	for fruit in model.state.fruits:
		var data: Dictionary = model.crop_data(fruit.crop)
		hud.add_action(
			body,
			"%s ×%d · 单价 %d" % [data.name, int(fruit.count), int(fruit.price)],
			_sale_quantity.bind(fruit.id),
			data.fruit_texture
		)
	var income: int = model.total_fruit_value()
	if income > 0:
		hud.add_action(
			body,
			"全部出售水果 · %d 金币" % income,
			func():
				_confirm(
					"全部出售水果",
					"出售背包内的全部水果，获得 %d 金币。" % model.total_fruit_value(),
					func(): _perform(model.sell_all())
				)
		)
	else:
		hud.add_text(body, "背包中没有水果，先回农田收获。")


func _sale_quantity(id: String) -> void:
	var fruit: Dictionary = model.find_item("fruits", id)
	if fruit.is_empty():
		return
	var body = hud.open_panel("出售 " + model.crop_data(fruit.crop).name)
	hud.add_text(body, "%s\n持有 %d 个，单价 %d 金币" % [fruit.id, int(fruit.count), int(fruit.price)])
	var quantity = _quantity(body, int(fruit.count))
	var summary = hud.add_text(body, "预计收入 %d 金币" % int(fruit.price))
	quantity.value_changed.connect(
		func(value): summary.text = "预计收入 %d 金币" % (int(value) * int(fruit.price))
	)
	hud.add_action(
		body,
		"确认出售",
		func():
			hud.close_panel()
			_perform(model.sell(id, int(quantity.value)))
	)


func _quantity(parent: Control, maximum: int) -> SpinBox:
	var quantity = SpinBox.new()
	quantity.min_value = 1
	quantity.max_value = maximum
	quantity.step = 1
	quantity.value = 1
	quantity.custom_minimum_size.y = 46
	parent.add_child(quantity)
	return quantity


func _open_manual() -> void:
	_cancel_preview()
	var body = hud.open_panel("果园手册")
	hud.add_text(
		body,
		"A / D 或左右方向键：移动\nE：与附近目标交互  ·  N：推进一回合\nB：背包  ·  P：选种  ·  Esc：关闭或取消\n手机：按住左下方向键，点右下按钮操作。",
		17
	)
	hud.add_text(body, "走路、买卖和切换场景不消耗回合。先安排清理，再推进。幼树占地与成树一致；树木不阻挡人物。成熟后主动收获，母树会保留并重新开花。", 17)
	hud.add_text(body, "平原环境：肥沃 3、日照优势 2。苹果成年后每回合结果，桃子和柑橘每两回合结果；首次种下均先成长一回合。", 17)
	hud.add_text(body, "授粉按花期重叠时长累计。同种邻树在 9 格内可以供粉，自身也可以供粉。水果表达来自母树与环境，种子继承双亲基因。", 17)
	hud.add_text(
		body,
		(
			"已收获 %d 批 · 累计销售 %d 金币 · 已解锁 %d / %d 格"
			% [
				int(model.state.harvest_count),
				int(model.state.sales),
				int(model.state.unlocked),
				int(model.config.world.cells)
			]
		)
	)
	var names: Array[String] = []
	for crop in model.state.discovered:
		names.append(model.crop_data(crop).name)
	hud.add_text(body, "已发现作物：" + ("、".join(names) if not names.is_empty() else "完成首次收获后记录"))
	hud.add_text(body, "最近回合报告")
	for report in model.state.turn_reports:
		hud.add_text(body, "第 %d 回合：\n%s" % [int(report.turn), "\n".join(report.lines)], 16)
	hud.add_text(body, "最近收获记录")
	for record in model.state.history:
		hud.add_text(
			body,
			"%s · 父本 %s · 收获于 %.1f 回合" % [record.id, record.father.id, float(record.harvested_at)],
			16
		)


func _genes_text(genes: Dictionary) -> String:
	var lines: Array[String] = []
	for trait in model.config.traits:
		lines.append(
			"%s [%d,%d]" % [model.config.traits[trait], int(genes[trait][0]), int(genes[trait][1])]
		)
	return "  ·  ".join(lines)


func _fruit_text(traits: Dictionary) -> String:
	return (
		"酸 %d / 甜 %d / 苦 %d · 香气 %.1f · 单果 %dg · 果数 %d · 种子 %d"
		% [
			int(traits.acid),
			int(traits.sweet),
			int(traits.bitter),
			float(traits.aroma),
			int(traits.weight),
			int(traits.count),
			int(traits.seed_count)
		]
	)


func _on_modal_changed(open: bool) -> void:
	player.blocked = open
	player.direction = 0.0
	player.velocity.x = 0.0
	hud.clear_controls()
	wait_for_release = true
	if not open:
		_refresh()


func _notification(what: int) -> void:
	if model == null:
		return
	if (
		what
		in [
			NOTIFICATION_APPLICATION_FOCUS_OUT,
			NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_WM_CLOSE_REQUEST
		]
	):
		hud.clear_controls()
		player.direction = 0.0
		wait_for_release = true
		GameManager.save_game()
		if what == NOTIFICATION_WM_CLOSE_REQUEST:
			get_tree().quit()


func _install_input() -> void:
	var bindings = {
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"interact": [KEY_E],
		"advance": [KEY_N],
		"inventory": [KEY_B],
		"plant": [KEY_P]
	}
	for action in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in bindings[action]:
			var event = InputEventKey.new()
			event.physical_keycode = key
			if not InputMap.action_has_event(action, event):
				InputMap.action_add_event(action, event)
