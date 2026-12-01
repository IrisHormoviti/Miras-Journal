extends CanvasLayer

var ref: Node2D
@onready var sprite: AnimatedSprite2D = $Sprite


func _init() -> void:
	hide()


func animate() -> void:
	show()
	sprite.hide()
	sprite.play("Hit")
	#var t := create_tween().set_ease(Tween.EASE_OUT)
	#t.tween_property($Sprite, "rotation_degrees", 15, 1).from(0)
	await Event.wait(3)
	queue_free()


func _on_sprite_frame_changed() -> void:
	if not sprite: return

	if ref == null:
		sprite.hide()
	else:
		sprite.show()
		sprite.position = ref.get_global_transform_with_canvas().origin
		sprite.scale = Global.camera.zoom
