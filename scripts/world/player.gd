extends CharacterBody2D

const WALK_SHEET = preload("res://assets/sprites/character/walk_spritesheet.png")

var model
var direction = 0.0
var blocked = false
var facing = 1
var sprite: AnimatedSprite2D


func _ready() -> void:
	sprite = AnimatedSprite2D.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position = Vector2(0, -24)
	sprite.scale = Vector2(2, 2)
	var frames = SpriteFrames.new()
	frames.remove_animation("default")
	frames.add_animation("walk")
	frames.set_animation_speed("walk", 10)
	frames.set_animation_loop("walk", true)
	frames.add_animation("idle")
	for index in range(9):
		var texture = AtlasTexture.new()
		texture.atlas = WALK_SHEET
		texture.region = Rect2((index % 3) * 32, floori(index / 3.0) * 32, 32, 32)
		frames.add_frame("walk", texture)
		if index == 0:
			frames.add_frame("idle", texture)
	sprite.sprite_frames = frames
	sprite.animation = "idle"
	add_child(sprite)


func _physics_process(delta: float) -> void:
	if model == null:
		return
	var horizontal = 0.0 if blocked else direction
	velocity.x = horizontal * float(model.config.world.walk_speed)
	velocity.y = minf(velocity.y + 980.0 * delta, 800.0)
	move_and_slide()
	position.x = clampf(position.x, model.config.world.walk_min, model.config.world.walk_max)
	if not is_zero_approx(horizontal):
		facing = -1 if horizontal < 0 else 1
		sprite.flip_h = facing < 0
		sprite.play("walk")
	else:
		sprite.play("idle")
	model.set_position(position.x, facing)


func restore_position() -> void:
	position = Vector2(float(model.state.player_x), float(model.config.world.ground_y))
	facing = int(model.state.facing)
	velocity = Vector2.ZERO
	if sprite != null:
		sprite.flip_h = facing < 0
