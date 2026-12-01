extends Control

signal thread_loaded

const area_spawn_path: NodePath = "/root/GameViewport/SubViewport"

var defeated: Array[String] = []
var preview: Texture
var data: SaveFile
var fader: Control

var status: ResourceLoader.ThreadLoadStatus
var progress: Array = []
var loaded_resource: String
var loading_scene := false
var load_failed := false
var loading_thread := false

var remembered_scene: Array[String] = []
var remembered_direction: Direction
var remembered_camera_zoom: Vector2 = Vector2(4, 4)
var traveled_pos: Vector2

@onready var t: Tween
@onready var can: CanvasLayer = $Can
@onready var BAR_DOWN_POS: Vector2 = $Can/Bars/Down.position
@onready var BAR_UP_POS: Vector2 = $Can/Bars/Up.position
@onready var BAR_LEFT_POS: Vector2 = $Can/Bars/Left.position
@onready var BAR_RIGHT_POS: Vector2 = $Can/Bars/Right.position


func _ready() -> void:
	can.hide()
	t = create_tween()
	t.tween_property(self, "position", position, 0)
	validate_save("user://Autosave.tres")


func _process(_delta: float) -> void:
	if loading_scene and !remembered_scene.is_empty():
		update_load_status(remembered_scene[0], true)

	if loading_thread:
		update_load_status(loaded_resource, false)


func update_load_status(path: String, is_scene_load: bool) -> void:
	status = ResourceLoader.load_threaded_get_status(path, progress)
	error_handle(status)

	if status == ResourceLoader.THREAD_LOAD_LOADED or (not is_scene_load and load_failed):
		if is_scene_load:
			loading_scene = false
		else:
			loading_thread = false

		thread_loaded.emit.call_deferred()


func save(filename: String = "Autosave", showicon := true) -> void:
	if not Global.player or not Global.room:
		UI.error("Cannot save right now")
		return

	print_rich("[color=green]Saving to user://" + filename + ".tres")

	if showicon:
		Transition.save_icon()

	SettingsManager.save_settings()
	Event.add_flag("day", Event.day)
	Event.add_flag("time", Event.time_of_day as int)

	data = SaveFile.new()
	data.title = filename
	data.party = Party.get_strarr()
	data.start_time = Global.first_start_time
	data.saved_time = Time.get_unix_time_from_system()
	data.play_time = Global.get_playtime()
	data.player_position = Global.player.global_position
	data.camera_index = Global.room.index
	data.complimentaries = Party.complimentaries
	data.defeated_enemies = defeated.duplicate()

	for mem in Party.members:
		var member := mem as PartyMember

		if member != null:
			data.members.append(member.save_to_dict())

	data.version = SaveFile.VERSION
	data.flags = Event.flags.duplicate()
	data.inventory = Item.save_to_strings()
	data.diary = Event.diary
	data.room = Global.room.scene_file_path.get_file().replace(".tscn", "")

	data.beastiary = Event.beastiary.duplicate()

	if Global.room.current_subroom != null:
		data.room += ";" + Global.room.current_subroom.name
		data.room_name = Global.room.current_subroom.Title
	else:
		data.room_name = Global.room.title

	ResourceSaver.save(data, "user://" + filename + ".tres")
	preview = await data.preview()


func load_game(filename: String = "Autosave", sound := true, predefined := false, close_first := true, transition_after_done := true) -> void:
	if sound:
		Audio.stop_music()
		Audio.ui_sound("Load")

	if filename == "File0":
		filename = "Autosave"
	var filepath := "res://database/IncludedSaves/" + filename + ".tres" if predefined else "user://" + filename + ".tres"

	if not FileAccess.file_exists(filepath):
		await save()

	print_rich("[color=green]Loading ", filepath, "\n")

	if is_instance_valid(Global.bt):
		Global.bt.free()

	Transition.load_icon()
	battle_bars(0)
	await Transition.close_in()
	if UI.is_open('Initializer'):
		UI.get_open("Initializer").dismiss_title()

	if not validate_save(filepath):
		Transition.unwipe()
		Transition.load_icon_close()
		return

	Battle.prevent_battles = true
	Event.textbox_kill()
	data = await load_res(filepath)
	Global.start_time = Time.get_unix_time_from_system()
	Global.first_start_time = data.start_time
	Global.save_time = data.play_time
	Party.complimentaries = data.complimentaries
	defeated = data.defeated_enemies.duplicate()
	Hud.ui_visible = true
	Hud.disabled = false
	Event.flags = data.flags.duplicate()
	Event.diary = data.diary
	print_rich("[color=green]Flags loaded: ", Event.flags)
	Event.day = Event.get_flag("day")
	Event.time_of_day = Event.get_flag("time") as Event.TOD
	get_tree().paused = true

	var temp_members: Array[Actor]
	for mem_dict in data.members:
		var codename: String = mem_dict.get("codename") if mem_dict.has("codename") else ""

		if codename.is_empty(): continue

		var loaded: Resource = await Loader.load_res("res://database/Party/" + codename + ".tres")
		var mem := loaded.duplicate() as PartyMember if loaded != null else null

		if mem == null:
			push_warning("Save references an invalid party member: " + codename)
			continue

		await mem.load_from_dict(mem_dict)
		temp_members.append(mem)

	if temp_members < Party.members:
		UI.toast("WARNING: This save file may have been created in an older version. Member data was missing.")
		for j in Party.members:
			var exists := false

			for i in temp_members:
				if i.codename == j.codename:
					exists = true

			if not exists:
				temp_members.append(j)

	Hud.levelup_chain.clear()
	Party.members = temp_members

	print_rich("[color=green]Current party: ", data.party)
	Party.set_to(data.party)
	for mem in Party.members:
		var member := mem as PartyMember

		if member != null:
			member.reset_static_info()

		mem.health = min(mem.health, mem.max_hp)
		mem.aura = min(mem.aura, mem.max_aura)

	Event.beastiary = data.beastiary.duplicate()

	# Drop entries whose enemy resource no longer exists, so a content update
	# cannot leave dead codenames in the journal.
	for i: String in Event.beastiary.duplicate():
		if not ResourceLoader.exists("res://database/Enemies/%s.tres" % i):
			Event.beastiary.erase(i)

	if !data:
		UI.error("This save file doen't exist", "WHERE FILE")

	if !data.room:
		UI.error("There's no room set in this savefile", "WHERE TF ARE YOU")

	Item.load_inventory(data.inventory)
	Item.verify_inventory()

	await travel_to(data.room, data.player_position, data.camera_index, null)

	if UI.is_open("MainMenu"):
		UI.get_node("MainMenu").queue_free()

	if UI.is_open("Options"):
		UI.get_node("Options").queue_free()

	Hud.shrink()

	if transition_after_done:
		await Transition.unwipe()
	else:
		await Event.take_control()
		Transition.load_icon_close()

	preview = (await data.preview())
	print_rich("[color=green]File loaded!\n-------------------------")
	await Event.wait()

	if is_instance_valid(Global.player):
		Global.player.look_to(Direction.DOWN)

		if (Battle.in_battle) and is_instance_valid(Battle.attacker):
			print_rich("[color=green]Too close to an enemy, auto escape")
			Global.player.position = Battle.attacker.battle_sequence.EscPosition * 24
			Loader.refresh()

	Battle.prevent_battles = false


## Start a brand new game: resets the flags, party and items, then plays the intro
func new_game() -> void:
	Global.first_start_time = Time.get_unix_time_from_system()

	# Hide any UI
	UI.kill("Textbox")
	UI.kill("Initializer")
	Hud.hide_all()
	# Initial flags
	Event.flags.clear()
	Event.add_flag("Meta/Started")
	Event.add_flag("Player/NoBag", true)
	Event.add_flag("UI/Disable", true)
	Event.add_flag("UI/HideDate", true)
	Event.add_flag("Meta/Veinet/Disable")
	Event.day = 0
	Event.time_of_day = Event.TOD.NIGHT
	# Initial Items
	Item.Inventory.clear()
	Item.add_item("Wallet", &"Key", false)
	Item.add_item("PenCase", &"Key", false)
	Item.add_item("FoldedPaper", &"Key", false)
	defeated.clear()
	# Reset party
	Party.reset_all_members()
	Party._init()
	Global.check.emit()

	# Now start the transition
	Transition.fade_in_out(Color.WHITE, 0, 7, 1)
	await travel_to("TempleWoods", Vector2.ZERO, 0, null, false)
	get_tree().paused = false
	# Skip intro shortcut
	if Input.is_action_pressed("Dash"):
		refresh()
		return

	Global.player.set_anim("OnFloor", false, true)
	Global.player.shadow(false)
	var tn := create_tween()
	tn.set_ease(Tween.EASE_OUT)
	tn.set_trans(Tween.TRANS_QUART)
	Hud.ui_visible = false
	tn.tween_property(Global.camera, "zoom", Vector2(6, 6), 6).from(Vector2(2, 2))
	save()
	await tn.finished
	tn = create_tween()
	tn.set_ease(Tween.EASE_OUT)
	tn.set_trans(Tween.TRANS_QUART)
	tn.set_parallel()
	var getup: Button = Global.room.get_node("GetUp")
	var options: Button = Global.room.get_node("Options")
	getup.show()
	options.show()
	options.position = Vector2(15, 600)
	tn.tween_property(getup, "position", Vector2(100, 512), 0.2).from(Vector2(120, 512))
	tn.tween_property(getup, "modulate", Color.WHITE, 0.2).from(Color.TRANSPARENT)
	tn.tween_property(getup, "size", Vector2(120, 33), 0.2).from(Vector2(41, 33))
	tn.tween_property(options, "position", Vector2(15, 583), 0.3).set_delay(1.5)
	while not getup.button_pressed or UI.is_open("Options"):
		if not is_instance_valid(getup): return
		options.icon = Controller.get_scheme().Start

		if options.button_pressed and not UI.is_open("Options"):
			await UI.options()
			options.button_pressed = false

		await Event.wait()
		if not is_instance_valid(getup): return

	getup.button_pressed = false
	tn = create_tween()
	tn.set_ease(Tween.EASE_OUT)
	tn.set_trans(Tween.TRANS_QUART)
	tn.set_parallel()
	Hud.disabled = true
	tn.tween_property(options, "position", Vector2(15, 600), 0.3)
	tn.tween_property(getup, "size", Vector2(41, 33), 0.1)
	tn.tween_property(getup, "modulate", Color.TRANSPARENT, 0.1)
	tn.tween_property(options, "modulate", Color.TRANSPARENT, 0.1)
	tn.tween_property(Global.camera, "zoom", Vector2(5, 5), 5)
	tn.tween_property(Global.player.get_node("%Shadow"), "modulate", Color.WHITE, 3).from(Color.TRANSPARENT).set_delay(3)
	await Global.player.set_anim("GetUp", true)
	Global.player.set_anim("IdleUp")
	Global.controllable = true
	Event.pop_tutorial("walk")
	options.hide()
	getup.hide()


func load_res(path: String) -> Resource:
	load_failed = false
	var frame := Global.process_frame

	if not SettingsManager.settings.high_res_textures:
		var low_res_path := path.replace(".png", "_low.png")

		if ResourceLoader.exists(low_res_path):
			path = low_res_path

	loaded_resource = path

	if ResourceLoader.exists(path):
		ResourceLoader.load_threaded_request(path, "")
	else:
		push_error("Resource " + path + " not found")
		return null

	loading_thread = true
	await thread_loaded

	var resource: Resource = ResourceLoader.load_threaded_get(path)

	if OS.is_debug_build():
		if Global.process_frame - frame > 1:
			print_rich("[color=#555555]\tLoaded resource: ", resource.resource_path.get_file(), "\t in ", Global.process_frame - frame, " frames")

	return resource


func travel_to_coords(sc: String, pos: Vector2 = Vector2.ZERO, camera_ind: int = 0, trans: Direction = Global.player.facing) -> void:
	travel_to(sc, Global.room.map_to_local(pos), camera_ind, trans)


## Takes the player to a specific room. Use ";" to specify a subroom, a marker or a transfer point
func travel_to(
	sc: String, pos: Vector2 = Vector2.ZERO,
	camera_ind: int = 0,
	trans: Variant = Global.player.facing if Global.player else remembered_direction,
	controllable := true
) -> void:

	if trans is String: trans = Direction.from_letter(trans)
	remembered_direction = trans

	print_rich(
		"[color=green]",
		"\nTraveling to room: ",
		sc.get_file().get_basename(),
		"\n\tCamera ID: ",
		camera_ind,
		"\n",
	)

	traveled_pos = pos

	remembered_scene.assign((sc.split(";").duplicate()))
	sc = remembered_scene[0]

	if not sc.ends_with(".tscn"):
		remembered_scene[0] = "res://rooms/" + sc + ".tscn"

	if remembered_scene[0] != "":
		ResourceLoader.load_threaded_request(remembered_scene[0])

	await Transition.wipe(trans)
	Hud.hide_all(false)
	get_tree().paused = true
	status = ResourceLoader.load_threaded_get_status(remembered_scene[0], progress)
	await get_tree().process_frame
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		await travel_done(controllable, camera_ind)
	else:
		if trans: Transition.load_icon()
		loading_scene = true
		await thread_loaded
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			await travel_done(controllable, camera_ind)


func travel_done(controllable := false, index: int = 0) -> void:
	Global.controllable = false
	get_tree().paused = true

	var look_dir: Direction = remembered_direction

	if is_instance_valid(Global.player):
		look_dir = Global.player.facing

	if Global.room:
		Global.room.queue_free()

	Event.npc_list.clear()
	DialogueManager._registered_contexts.clear()
	if UI.is_open("MainMenu"):
		UI.get_node("MainMenu").queue_free()

	var area_packed: PackedScene = ResourceLoader.load_threaded_get(remembered_scene[0])

	if area_packed == null:
		return

	var area: Room = area_packed.instantiate()
	area.index = index
	get_node(area_spawn_path).add_child(area)

	await area.initialized
	Global.check.emit()

	Global.camera.position_smoothing_enabled = false

	if remembered_scene.size() > 1:
		var new_pos: Vector2 = Global.room.go_to_subroom(remembered_scene[1])
		print(new_pos)
		if new_pos != Vector2.ZERO and traveled_pos == Vector2.ZERO:
			traveled_pos = new_pos

	if Global.player:
		if traveled_pos != Vector2.ZERO:
			Global.player.collision(false)
			Global.player.global_position = traveled_pos

		for i in Global.room.followers:
			i.position = traveled_pos

		if controllable and look_dir != null:
			Global.player.look_to(look_dir)

	Global.camera.position = traveled_pos

	#Global.camera.position_smoothing_enabled = true
	get_tree().paused = false

	if controllable:
		await Hud.show_all(false, false)
		await Event.wait(0.1, false)
		Hud.shrink(true)
		Event.give_control(false)
	else:
		Global.controllable = false

	if remembered_direction:
		Transition.unwipe()

	Transition.load_icon_close()


func animate_bars_in(letter: String) -> void:
	match letter:
		"U":
			t.tween_property($Can/Bars/Down, "position", Vector2(-200, -200), 0.3)

		"D":
			t.tween_property($Can/Bars/Up, "position", Vector2(-200, -200), 0.3)

		"R":
			t.tween_property($Can/Bars/Left, "position", Vector2(-200, -200), 0.3)

		"L":
			t.tween_property($Can/Bars/Right, "position", Vector2(-200, -200), 0.3)

		_:
			t.tween_property($Can/Bars/Down, "position", Vector2(-200, -126), 0.3)
			t.tween_property($Can/Bars/Up, "position", Vector2(-200, -200), 0.3)
			t.tween_property($Can/Bars/Left, "position", Vector2(-200, -200), 0.3)
			t.tween_property($Can/Bars/Right, "position", Vector2(-200, -200), 0.3)


func reset_bars(letter: String) -> void:
	match letter:
		"U":
			$Can/Bars/Up.position = Vector2(-200, -200)
			$Can/Bars/Down.position = BAR_DOWN_POS

		"D":
			$Can/Bars/Down.position = Vector2(-200, -200)
			$Can/Bars/Up.position = BAR_UP_POS

		"R":
			$Can/Bars/Right.position = Vector2(-200, -200)
			$Can/Bars/Left.position = BAR_LEFT_POS

		"L":
			$Can/Bars/Left.position = Vector2(-200, -200)
			$Can/Bars/Right.position = BAR_RIGHT_POS

		_:
			$Can/Bars/Up.position = Vector2(-200, -200)
			$Can/Bars/Down.position = Vector2(-200, -200)
			$Can/Bars/Right.position = Vector2(-200, -200)
			$Can/Bars/Left.position = Vector2(-200, -200)


func restore_bars(dir: String = "") -> void:
	$Can/Bars/Down.global_position = BAR_DOWN_POS
	$Can/Bars/Up.global_position = BAR_UP_POS
	$Can/Bars/Left.global_position = BAR_LEFT_POS
	$Can/Bars/Right.global_position = BAR_RIGHT_POS


func is_in_transition() -> bool:
	return not (
			$Can/Bars/Down.global_position == BAR_DOWN_POS and
			$Can/Bars/Up.global_position == BAR_UP_POS and
			$Can/Bars/Left.global_position == BAR_LEFT_POS and
			$Can/Bars/Right.global_position == BAR_RIGHT_POS
	)


func battle_bars(x: int, time: float = 0.5, easing := Tween.EASE_IN_OUT) -> void:
	if is_instance_valid(t):
		t.kill()

	can.layer = 1
	can.show()
	t = create_tween().set_parallel(true).set_ease(easing).set_trans(Tween.TRANS_QUART)

	match x:
		0:
			t.tween_property($Can/Bars/Down, "global_position", BAR_DOWN_POS, time)
			t.tween_property($Can/Bars/Up, "global_position", BAR_UP_POS, time)

		1:
			t.tween_property($Can/Bars/Down, "global_position", Vector2(-235, 700), time)
			t.tween_property($Can/Bars/Up, "global_position", Vector2(-156, -1050), time)
			t.tween_property($Can/Bars, "self_modulate", Color(1, 1, 1, 0.5), time)

		2:
			t.tween_property($Can/Bars/Down, "global_position", Vector2(-235, 600), time)
			t.tween_property($Can/Bars/Up, "global_position", Vector2(-156, -900), time)
			t.tween_property($Can/Bars, "self_modulate", Color(1, 1, 1, 0.7), time)

		3:
			t.tween_property($Can/Bars/Down, "global_position", Vector2(-235, 550), time)
			t.tween_property($Can/Bars/Up, "global_position", Vector2(-156, -850), time)
			t.tween_property($Can/Bars, "self_modulate", Color(1, 1, 1, 0.9), time)

		4:
			t.tween_property($Can/Bars/Down, "global_position", Vector2(-235, 133), time)
			t.tween_property($Can/Bars/Up, "global_position", Vector2(-156, -400), time)
			t.tween_property($Can/Bars, "self_modulate", Color(1, 1, 1, 1), time / 2)
			

	await t.finished


func error_handle(res: ResourceLoader.ThreadLoadStatus) -> void:
	if res == ResourceLoader.THREAD_LOAD_FAILED:
		UI.toast("A resource failed to load! \nPress F1 to check the logs.")
		load_failed = true
		loading_thread = false

		if loading_scene:
			loading_scene = false
			UI.error("The room failed to load.")


func chase_mode() -> void:
	remembered_camera_zoom = Global.camera.zoom


func validate_save(savefile: String) -> bool:
	if FileAccess.file_exists(savefile):
		var file: SaveFile = load(savefile)

		if is_instance_valid(file):
			if file.version == SaveFile.VERSION or not file.version:
				return true
			else:
				# To read resource properties not in the current class, i need to load it as a config file
				print_rich("[color=green]!!! THE SAVE IS FROM AN INCOMPATIBLE VERSION")
				print_rich("[color=green]attempting to migrate from ", file.version)
				file = file.migrate()

				if file != null:
					ResourceSaver.save(file, savefile)
					return true
				else:
					UI.warning(
						"Sorry but the stored save data is from an incompatible version, and cannot be migrated. You might have to start a new game or use the proper version of the game.", "ERROR", ["Okay fine"]
					)
					UI.options(1)
					return false
		else:
			UI.warning("The stored save data could not be loaded. You might have to start a new game.", "ERROR", ["Okay"])
			UI.options(1)
			return false
	else:
		return false


func refresh() -> void:
	await Loader.save()
	Loader.load_game()
	print(Input.should_ignore_device(0x28de0, 0x11ff))
