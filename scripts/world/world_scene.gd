extends Node2D
## Fixed-camera side view. Only actors and the ground participate in physics.

const BACKGROUND = preload("res://assets/sprites/backgrounds/plains_background.png")
const TERRAIN = preload("res://assets/sprites/terrain/grass_soil_tileset.png")
const TREE = preload("res://assets/sprites/trees/tree_base.png")
const SAPLING = preload("res://assets/sprites/trees/sapling.png")

@export_enum("farm", "shop") var location = "farm"

var model
var font: Font
var textures: Dictionary = {}
var target: Dictionary = {}
var preview: Dictionary = {}


func configure(game_model, game_font: Font) -> void:
	model = game_model
	font = game_font
	for crop in model.config.crops:
		var data: Dictionary = model.crop_data(crop)
		textures[crop] = {
			"fruit": load(data.fruit_texture),
			"flower": load(data.flower_texture),
			"seed": load(data.seed_texture)
		}
	queue_redraw()


func _draw() -> void:
	if model == null or font == null:
		return
	var viewport_size = get_viewport_rect().size
	var padding = (viewport_size - Vector2(960, 540)) * .5
	var ground = float(model.config.world.ground_y)
	draw_texture_rect(
		BACKGROUND, Rect2(-padding, Vector2(viewport_size.x, ground + padding.y + 22)), false
	)
	draw_rect(Rect2(-1000, ground, 3000, 1200), Color("744c32"))
	# Sample only continuous top-face and interior patches from the source atlas.
	# Never stamp the entire mixed tileset as one ground tile.
	for x in range(-1008, 2000, 48):
		draw_texture_rect_region(TERRAIN, Rect2(x, ground, 48, 32), Rect2(80, 16, 24, 16))
		for y in range(int(ground) + 32, 700, 32):
			draw_texture_rect_region(
				TERRAIN, Rect2(x, y, 48, 32), Rect2(56, 48, 24, 16), Color(.86, .85, .83)
			)
	if location == "farm":
		_draw_farm(ground)
	else:
		_draw_shop(ground)
	_draw_target(ground)


func _draw_farm(ground: float) -> void:
	var world: Dictionary = model.config.world
	var locked_x = float(world.grid_x) + int(model.state.unlocked) * float(world.cell_width)
	if int(model.state.unlocked) < int(world.cells):
		draw_rect(
			Rect2(
				locked_x,
				ground,
				(int(world.cells) - int(model.state.unlocked)) * float(world.cell_width),
				18
			),
			Color(.23, .23, .19, .6)
		)
		_sign(locked_x, ground, "扩地", Color("9a7850"))
	for obstacle in model.state.obstacles:
		var x = model.anchor(obstacle.start, obstacle.cells)
		if obstacle.kind == "rock":
			var points = PackedVector2Array(
				[
					Vector2(x - 28, ground),
					Vector2(x - 32, ground - 15),
					Vector2(x - 13, ground - 30),
					Vector2(x + 9, ground - 34),
					Vector2(x + 28, ground - 18),
					Vector2(x + 30, ground)
				]
			)
			draw_colored_polygon(points, Color("747b78"))
			draw_line(Vector2(x - 13, ground - 28), Vector2(x + 9, ground - 31), Color("bac1a8"), 4)
			draw_line(Vector2(x + 4, ground - 24), Vector2(x - 2, ground - 9), Color("4b5553"), 3)
		else:
			for i in range(7):
				var base = Vector2(x - 20 + i * 6, ground)
				var tip = base + Vector2(-9 + (i * 7) % 19, -14 - (i * 11) % 20)
				draw_line(base, tip, Color("596b32") if i % 2 == 0 else Color("91a64a"), 4)
		if obstacle.working:
			_text(Vector2(x, ground - 43), "清理 · %d 回合" % int(obstacle.remaining), 15)
	for tree in model.state.trees:
		var x = model.anchor(tree.start, tree.cells)
		if tree.phase == "sapling":
			draw_texture_rect(SAPLING, Rect2(x - 66, ground - 110, 128, 128), false)
		else:
			draw_texture_rect(TREE, Rect2(x - 97.5, ground - 169.5, 192, 192), false)
			var positions = [Vector2(-37, -105), Vector2(0, -133), Vector2(35, -105)]
			for offset in positions:
				var size = 36.0 if tree.phase == "flower" else 44.0
				if tree.phase == "fruit":
					size = 26.0
				var texture: Texture2D = (
					textures[tree.crop].flower
					if tree.phase == "flower"
					else textures[tree.crop].fruit
				)
				var color = Color(.75, .9, .65) if tree.phase == "fruit" else Color.WHITE
				draw_texture_rect(
					texture,
					Rect2(
						Vector2(x, ground) + offset - Vector2.ONE * size * .5, Vector2.ONE * size
					),
					false,
					color
				)
		if tree.phase == "ready":
			_text(Vector2(x, ground - 179), "可收获", 15, Color("fff1ad"))
	if not preview.is_empty():
		var left = float(world.grid_x) + int(preview.start) * float(world.cell_width)
		var width = int(preview.cells) * float(world.cell_width)
		var color = Color("b3e880") if preview.valid else Color("f59679")
		draw_rect(Rect2(left, ground + 3, width, 14), Color(color, .45))
		draw_rect(Rect2(left, ground - 2, width, 22), color, false, 2)
		for i in range(int(preview.cells) + 1):
			draw_line(
				Vector2(left + i * world.cell_width, ground),
				Vector2(left + i * world.cell_width, ground + 16),
				color,
				1
			)
		draw_texture_rect(
			SAPLING, Rect2(left + width * .5 - 66, ground - 110, 128, 128), false, Color(color, .55)
		)
	_sign(float(world.farm_exit_x), ground, "商店 >", Color("a67544"))


func _draw_shop(ground: float) -> void:
	# A simple open-air shop makes the existing scenery and fruit icons useful.
	draw_rect(Rect2(200, 206, 550, 12), Color("58402e"))
	for x in [212, 738]:
		draw_rect(Rect2(x, 212, 10, ground - 212), Color("6b4c31"))
	for i in range(11):
		draw_rect(
			Rect2(200 + i * 50, 186, 50, 27), Color("d6a45c") if i % 2 == 0 else Color("eece87")
		)
	for crop in model.config.crops:
		var data: Dictionary = model.crop_data(crop)
		var x = float(data.shelf_x)
		draw_rect(Rect2(x - 65, ground - 90, 130, 12), Color("b77e48"))
		draw_rect(Rect2(x - 61, ground - 78, 9, 78), Color("65442e"))
		draw_rect(Rect2(x + 52, ground - 78, 9, 78), Color("65442e"))
		draw_texture_rect(textures[crop].fruit, Rect2(x - 48, ground - 147, 64, 64), false)
		draw_texture_rect(textures[crop].seed, Rect2(x + 6, ground - 126, 40, 40), false)
		_text(Vector2(x, ground - 52), data.name + "种子", 18)
		_text(Vector2(x, ground - 27), "%d 金币" % int(data.seed_price), 16, Color("ffe1a0"))
	var sell_x = float(model.config.world.sell_x)
	draw_rect(Rect2(sell_x - 29, ground - 47, 58, 47), Color("9f703f"))
	for y in range(3):
		draw_line(
			Vector2(sell_x - 28, ground - 40 + y * 14),
			Vector2(sell_x + 28, ground - 40 + y * 14),
			Color("62482f"),
			3
		)
	_text(Vector2(sell_x, ground - 61), "水果收购", 17)
	_sign(float(model.config.world.shop_exit_x), ground, "< 农田", Color("a67544"))


func _draw_target(ground: float) -> void:
	if target.is_empty() or not preview.is_empty():
		return
	var x = float(target.x)
	draw_rect(Rect2(x - 19, ground + 3, 38, 4), Color("f8da85"))
	if target.kind == "tree":
		var tree: Dictionary = model.find_item("trees", target.id)
		if not tree.is_empty():
			var left = (
				float(model.config.world.grid_x)
				+ int(tree.start) * float(model.config.world.cell_width)
			)
			draw_rect(
				Rect2(left, ground + 9, int(tree.cells) * float(model.config.world.cell_width), 5),
				Color(.95, .85, .53, .6)
			)


func _sign(x: float, ground: float, caption: String, color: Color) -> void:
	draw_rect(Rect2(x - 3, ground - 48, 6, 48), Color("654a35"))
	draw_rect(Rect2(x - 31, ground - 65, 62, 28), color)
	_text(Vector2(x, ground - 45), caption, 16)


func _text(position_value: Vector2, text_value: String, size: int, color = Color("fff4d9")) -> void:
	var width = font.get_string_size(text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var start = position_value - Vector2(width * .5, 0)
	draw_string_outline(
		font, start, text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 3, Color("433b2d")
	)
	draw_string(font, start, text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
