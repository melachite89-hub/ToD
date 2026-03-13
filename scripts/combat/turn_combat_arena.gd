# turn_combat_arena.gd
# Root node: Node3D  (res://scenes/combat/turn_combat_arena.tscn)
# All UI lives on a CanvasLayer child — built procedurally.
# 3D world: room .glb + unit model (left) + enemy model (right)
# Camera: fixed 3/4 angle framing both models
#
# Lives in: res://scripts/combat/turn_combat_arena.gd

extends Node3D

# ── Phase ─────────────────────────────────────────────────────────────────────
enum Phase { PLAYER_TURN, ENEMY_TURN, ANIMATING, GAME_OVER }
var _phase: Phase = Phase.PLAYER_TURN

# ── Combat data ───────────────────────────────────────────────────────────────
var _enemy:        EnemyData         = null
var _weapon:       WeaponData        = null
var _unit_config:  CombatModelConfig = null
var _enemy_config: CombatModelConfig = null

var _draw_pile: Array = []
var _hand:      Array = []
var _discard:   Array = []
var _energy:    int   = 0
var _turn:      int   = 0

# ── Player status ─────────────────────────────────────────────────────────────
var _p_shield:       int   = 0
var _p_hots:         Array = []
var _p_dodge:        bool  = false
var _p_miss_attacks: int   = 0
var _p_miss_chance:  float = 0.0

# ── Card-play modifiers ───────────────────────────────────────────────────────
var _next_crit_bonus:  float = 0.0
var _next_card_double: bool  = false
var _next_atk_bonus:   int   = 0
var _bonus_stacks:     int   = 0

# ── Enemy status ──────────────────────────────────────────────────────────────
var _e_bleed:  int = 0
var _e_shield: int = 0

# ── Discard mode ──────────────────────────────────────────────────────────────
var _awaiting_discard: bool = false

# ── 3D scene refs ─────────────────────────────────────────────────────────────
var _unit_model:  Node3D          = null
var _enemy_model: Node3D          = null
var _unit_anim:   AnimationPlayer = null
var _enemy_anim:  AnimationPlayer = null

# ── UI refs ───────────────────────────────────────────────────────────────────
var _ui_layer:       CanvasLayer   = null
var _enemy_name_lbl: Label         = null
var _intent_lbl:     Label         = null
var _enemy_hp_bar:   ProgressBar   = null
var _enemy_hp_lbl:   Label         = null
var _e_status_lbl:   Label         = null
var _p_hp_bar:       ProgressBar   = null
var _p_hp_lbl:       Label         = null
var _p_status_lbl:   Label         = null
var _energy_lbl:     Label         = null
var _deck_lbl:       Label         = null
var _discard_lbl:    Label         = null
var _end_turn_btn:   Button        = null
var _hand_container: HBoxContainer = null
var _log_lbl:        Label         = null
var _crit_lbl:       Label         = null

const RARITY_COLOR := {
	"starter":   Color(0.58, 0.58, 0.58),
	"common":    Color(0.88, 0.88, 0.88),
	"uncommon":  Color(0.30, 0.85, 0.45),
	"rare":      Color(1.00, 0.78, 0.20),
	"legendary": Color(0.90, 0.45, 1.00),
}

# ── Camera / model placement ──────────────────────────────────────────────────
const CAM_POSITION:    Vector3 = Vector3(0.0,  2.2, 4.5)
const CAM_ROT_DEG:     Vector3 = Vector3(-18.0, 0.0, 0.0)
const UNIT_POSITION:   Vector3 = Vector3(-1.6,  0.0, 0.0)
const UNIT_ENTRY_POS:  Vector3 = Vector3(-6.5,  0.0, 0.0)   # off-screen left, walk-in start
const UNIT_EXIT_POS:   Vector3 = Vector3( 6.5,  0.0, 0.0)   # off-screen right, walk-out end
const ENEMY_POSITION:  Vector3 = Vector3( 1.6,  0.0, 0.0)
const CONFIG_DIR:      String  = "res://data/dev/unit_configs/"

var _unit_floor_y:  float   = 0.0
var _unit_idle_xz:  Vector2 = Vector2(-1.6,  0.0)
var _enemy_idle_xz: Vector2 = Vector2( 1.6,  0.0)

# ─────────────────────────────────────────────────────────────────────────────
func _ready() -> void:
	var enemy_id: String = Engine.get_meta("pending_enemy", "skeleton_grunt")
	_enemy  = EnemyLibrary.get_enemy(enemy_id)
	_weapon = WeaponLibrary.get_weapon(_weapon_id_for(RunState.unit.equipped_weapon_tag))

	_draw_pile = RunState.deck.duplicate()
	_draw_pile.shuffle()

	_load_room()   # reads camera + unit_floor_y from JSON, calls _setup_camera internally
	_load_unit_model()   # spawns off-screen, walks in — calls _start_player_turn when done
	_load_enemy_model()
	_build_ui()

# ─────────────────────────────────────────────────────────────────────────────
# 3D world
# ─────────────────────────────────────────────────────────────────────────────
func _setup_camera(pos: Vector3 = CAM_POSITION, rot: Vector3 = CAM_ROT_DEG) -> void:
	var cam := Camera3D.new()
	cam.position         = pos
	cam.rotation_degrees = rot
	cam.current          = true
	add_child(cam)

	# Basic world lighting
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
	light.light_energy     = 1.2
	add_child(light)

	var ambient := WorldEnvironment.new()
	var env     := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color  = Color(0.25, 0.20, 0.30)
	env.ambient_light_energy = 0.6
	ambient.environment      = env
	add_child(ambient)

const ROOM_CONFIG_DIR: String  = "res://data/dev/room_configs/"
const NODE_KEY_PREFIX := {
	"pass":     "mountain_pass_",
	"crypt":    "crypt_",
	"dungeon":  "dungeon_",
	"farmland": "farmland_",
	"city":     "city_",
	"castle":   "castle_",
}

func _load_room() -> void:
	var node_key: String = NodeRun.get_node_key()
	var prefix: String   = NODE_KEY_PREFIX.get(node_key, node_key + "_")

	var matches: Array = []
	var dir := DirAccess.open(ROOM_CONFIG_DIR)
	if dir:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if fname.ends_with(".json") and fname.begins_with(prefix):
				matches.append(ROOM_CONFIG_DIR + fname)
			fname = dir.get_next()
		dir.list_dir_end()

	if matches.is_empty():
		_setup_camera()
		_build_fallback_room()
		return

	var chosen: String = matches[randi() % matches.size()]
	var f := FileAccess.open(chosen, FileAccess.READ)
	if not f:
		_setup_camera()
		_build_fallback_room()
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary:
		_setup_camera()
		_build_fallback_room()
		return

	# Apply per-room camera and unit floor height saved from room editor
	var cp: Array = data.get("camera_pos", [CAM_POSITION.x, CAM_POSITION.y, CAM_POSITION.z])
	var cr: Array = data.get("camera_rot", [CAM_ROT_DEG.x,  CAM_ROT_DEG.y,  CAM_ROT_DEG.z])
	_unit_floor_y = float(data.get("unit_floor_y", 0.0))
	var uip: Array = data.get("unit_idle_pos", [-1.6, 0.0])
	var ppa: Array = data.get("prop_pos",      [ 1.6, 0.0])
	_unit_idle_xz  = Vector2(float(uip[0]), float(uip[1]))
	_enemy_idle_xz = Vector2(float(ppa[0]), float(ppa[1]))
	_setup_camera(Vector3(cp[0], cp[1], cp[2]), Vector3(cr[0], cr[1], cr[2]))

	var props_root := Node3D.new()
	add_child(props_root)
	for pd in data.get("props", []):
		var model_path: String = pd.get("path", "")
		if model_path.is_empty() or not ResourceLoader.exists(model_path):
			continue
		var packed: PackedScene = load(model_path)
		if packed == null:
			continue
		var node := packed.instantiate() as Node3D
		var pa: Array = pd.get("pos",   [0.0, 0.0, 0.0])
		var ra: Array = pd.get("rot",   [0.0, 0.0, 0.0])
		var sa: Array = pd.get("scale", [1.0, 1.0, 1.0])
		node.position         = Vector3(pa[0], pa[1], pa[2])
		node.rotation_degrees = Vector3(ra[0], ra[1], ra[2])
		node.scale            = Vector3(sa[0], sa[1], sa[2])
		props_root.add_child(node)

func _build_fallback_room() -> void:
	var ground      := MeshInstance3D.new()
	var mesh        := PlaneMesh.new()
	mesh.size       = Vector2(14.0, 10.0)
	ground.mesh     = mesh
	var mat         := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.11, 0.10)
	mat.roughness   = 0.9
	ground.material_override = mat
	add_child(ground)

# Builds a CombatModelConfig at runtime from the JSON saved by the unit editor.
# model_key examples: "cavern/3d/brute_model", "mountainpass/copper_hero"
func _load_config_from_json(model_key: String) -> CombatModelConfig:
	var path := CONFIG_DIR + model_key + ".json"
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if not data is Dictionary:
		return null

	var cfg := CombatModelConfig.new()
	cfg.model_path = data.get("model_path", "")   # written by unit editor on save
	var anims: Dictionary = data.get("animations", {})

	cfg.anims_idle   = _to_str_array(anims.get("idle",      []))
	cfg.anims_walk   = _to_str_array(anims.get("walk",      []))
	cfg.anims_attack = _to_str_array(anims.get("attack",    []))
	cfg.anims_hurt   = _to_str_array(anims.get("get_hit",   []))
	cfg.anims_death  = _to_str_array(anims.get("death",     []))

	# Build weapon attachments from JSON
	var weapons: Dictionary = data.get("weapons", {})
	for tag: String in weapons:
		var wd: Dictionary = weapons[tag]
		if wd.get("bone", "") == "":
			continue   # skip unset attachments
		var wa          := WeaponAttachment.new()
		wa.bone_name     = wd.get("bone", "")
		var off: Array   = wd.get("offset",   [0.0, 0.0, 0.0])
		var rot: Array   = wd.get("rotation", [0.0, 0.0, 0.0])
		var scl: Array   = wd.get("scale",    [1.0, 1.0, 1.0])
		wa.position_offset  = Vector3(off[0], off[1], off[2])
		wa.rotation_degrees = Vector3(rot[0], rot[1], rot[2])
		wa.scale            = Vector3(scl[0], scl[1], scl[2])
		cfg.weapon_attachments[tag] = wa
	return cfg

func _to_str_array(raw: Array) -> Array[String]:
	var out: Array[String] = []
	for v in raw:
		out.append(str(v))
	return out

func _load_unit_model() -> void:
	var unit:     UnitData = RunState.unit
	_unit_config = _load_config_from_json(unit.model_key)

	# Try paths in priority order — first hit wins
	var candidates: Array[String] = []
	if _unit_config and _unit_config.model_path != "":
		candidates.append(_unit_config.model_path)
	candidates.append("res://assets/models/units/%s.glb"  % unit.model_key)
	candidates.append("res://assets/models/units/%s.tscn" % unit.model_key)

	var model_path: String = ""
	for candidate in candidates:
		if ResourceLoader.exists(candidate):
			model_path = candidate
			break

	if model_path.is_empty():
		push_error("[combat] Unit model not found. Tried: %s" % ", ".join(candidates))
		_on_unit_entered()   # still start the turn without a model
		return
	var packed: PackedScene = load(model_path)
	if packed == null:
		push_error("[combat] Failed to load PackedScene: %s" % model_path)
		_on_unit_entered()
		return

	_unit_model          = packed.instantiate() as Node3D
	_unit_model.position = Vector3(UNIT_ENTRY_POS.x, _unit_floor_y, UNIT_ENTRY_POS.z)
	add_child(_unit_model)

	_unit_anim = _find_anim_player(_unit_model)
	_attach_weapon(_unit_model, unit.equipped_weapon_tag)

	# Play walk animation while moving into position
	var walk_anim := ""
	if _unit_config:
		walk_anim = _unit_config.pick_walk()
	if _unit_anim and not walk_anim.is_empty() and _unit_anim.has_animation(walk_anim):
		_unit_anim.play(walk_anim)

	# Tween from entry position to combat position, then hand off to idle + turn start
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_model, "position", Vector3(_unit_idle_xz.x, _unit_floor_y, _unit_idle_xz.y), 1.1)
	tween.tween_callback(_on_unit_entered)

func _on_unit_entered() -> void:
	# Switch from walk to idle loop, then start the player's first turn
	if _unit_anim and _unit_config:
		_play_anim(_unit_anim, _unit_config.pick_idle(), true)
	_start_player_turn()

func _load_enemy_model() -> void:
	_enemy_config = _load_config_from_json(_enemy.id)

	var candidates: Array[String] = []
	if _enemy_config and _enemy_config.model_path != "":
		candidates.append(_enemy_config.model_path)
	candidates.append("res://assets/models/units/%s.glb"  % _enemy.id)
	candidates.append("res://assets/models/units/%s.tscn" % _enemy.id)
	candidates.append("res://assets/models/enemies/%s.glb"  % _enemy.id)
	candidates.append("res://assets/models/enemies/%s.tscn" % _enemy.id)

	var model_path: String = ""
	for candidate in candidates:
		if ResourceLoader.exists(candidate):
			model_path = candidate
			break

	if model_path.is_empty():
		push_error("[combat] Enemy model not found for '%s'. Tried: %s" % [_enemy.id, ", ".join(candidates)])
		return
	var packed: PackedScene = load(model_path)
	if packed == null:
		push_error("[combat] Failed to load enemy PackedScene: %s" % model_path)
		return
	_enemy_model                  = packed.instantiate() as Node3D
	_enemy_model.position = Vector3(_enemy_idle_xz.x, _unit_floor_y, _enemy_idle_xz.y)
	_enemy_model.rotation_degrees = Vector3(0.0, 180.0, 0.0)   # face player
	add_child(_enemy_model)

	_enemy_anim = _find_anim_player(_enemy_model)
	if _enemy_anim and _enemy_config:
		_play_anim(_enemy_anim, _enemy_config.pick_idle(), true)

# ── Weapon attachment ─────────────────────────────────────────────────────────
func _attach_weapon(model: Node3D, weapon_tag: String) -> void:
	if _unit_config == null or model == null:
		return
	var attach: WeaponAttachment = _unit_config.get_weapon_attachment(weapon_tag)
	if attach == null or attach.weapon_model_path.is_empty():
		return
	if not ResourceLoader.exists(attach.weapon_model_path):
		return

	var packed: PackedScene = load(attach.weapon_model_path)
	if packed == null:
		return
	var wep := packed.instantiate() as Node3D

	var skeleton: Skeleton3D = _find_skeleton(model)
	if skeleton == null:
		wep.position        = attach.position_offset
		wep.rotation_degrees = attach.rotation_degrees
		wep.scale           = attach.scale
		model.add_child(wep)
		return

	var bone_idx: int = skeleton.find_bone(attach.bone_name)
	if bone_idx == -1:
		push_warning("Bone '%s' not found on %s" % [attach.bone_name, model.name])
		model.add_child(wep)
		return

	var ba        := BoneAttachment3D.new()
	ba.bone_name  = attach.bone_name
	skeleton.add_child(ba)
	wep.position        = attach.position_offset
	wep.rotation_degrees = attach.rotation_degrees
	wep.scale           = attach.scale
	ba.add_child(wep)

# ─────────────────────────────────────────────────────────────────────────────
# Animation helpers
# ─────────────────────────────────────────────────────────────────────────────
func _find_anim_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var r := _find_anim_player(child)
		if r:
			return r
	return null

func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var r := _find_skeleton(child)
		if r:
			return r
	return null

# Play an animation. If looping=true play and forget. If false play once.
func _play_anim(player: AnimationPlayer, anim_name: String, looping: bool) -> void:
	if player == null or anim_name.is_empty():
		return
	if not player.has_animation(anim_name):
		push_warning("Animation '%s' not found." % anim_name)
		return
	player.play(anim_name)
	if looping:
		# Re-queue after finish to loop
		if not player.animation_finished.is_connected(_on_idle_loop.bind(player)):
			player.animation_finished.connect(_on_idle_loop.bind(player), CONNECT_ONE_SHOT)

func _on_idle_loop(finished_name: String, player: AnimationPlayer) -> void:
	# Only loop if still playing the same idle
	if player and is_instance_valid(player):
		player.play(finished_name)
		player.animation_finished.connect(_on_idle_loop.bind(player), CONNECT_ONE_SHOT)

# Play a one-shot enemy animation then call on_done.
# Awaits animation_finished signal so full anim plays before resolving.
func _play_enemy_anim_once(action: String, on_done: Callable) -> void:
	_phase = Phase.ANIMATING

	if _enemy_anim == null or _enemy_config == null:
		await get_tree().create_timer(0.5).timeout
		_phase = Phase.ENEMY_TURN
		on_done.call()
		return

	var anim_name: String = ""
	match action:
		"attack": anim_name = _enemy_config.pick_attack()
		"hurt":   anim_name = _enemy_config.pick_hurt()
		"death":  anim_name = _enemy_config.pick_death()

	if anim_name.is_empty() or not _enemy_anim.has_animation(anim_name):
		await get_tree().create_timer(0.5).timeout
		_return_enemy_to_idle()
		_phase = Phase.ENEMY_TURN
		on_done.call()
		return

	# Disconnect any existing idle loop so it doesn't fight us
	if _enemy_anim.animation_finished.is_connected(_on_idle_loop.bind(_enemy_anim)):
		_enemy_anim.animation_finished.disconnect(_on_idle_loop.bind(_enemy_anim))

	_enemy_anim.play(anim_name)
	await _enemy_anim.animation_finished
	_return_enemy_to_idle()
	_phase = Phase.ENEMY_TURN
	on_done.call()

func _return_enemy_to_idle() -> void:
	if _enemy_anim and _enemy_config:
		var idle := _enemy_config.pick_idle()
		_play_anim(_enemy_anim, idle, true)

# Unit anims are fire-and-forget — combat doesn't wait on player animations
func _play_unit_anim_once(action: String) -> void:
	if _unit_anim == null or _unit_config == null:
		return
	var anim_name: String = ""
	match action:
		"attack": anim_name = _unit_config.pick_attack()
		"hurt":   anim_name = _unit_config.pick_hurt()
		"death":  anim_name = _unit_config.pick_death()
		_:        anim_name = _unit_config.pick_idle()
	if anim_name.is_empty() or not _unit_anim.has_animation(anim_name):
		return
	# Disconnect idle loop, play anim, reconnect idle when done
	if _unit_anim.animation_finished.is_connected(_on_idle_loop.bind(_unit_anim)):
		_unit_anim.animation_finished.disconnect(_on_idle_loop.bind(_unit_anim))
	_unit_anim.play(anim_name)
	_unit_anim.animation_finished.connect(
		func(_n: String): _play_anim(_unit_anim, _unit_config.pick_idle(), true),
		CONNECT_ONE_SHOT)

# ─────────────────────────────────────────────────────────────────────────────
# Turn flow
# ─────────────────────────────────────────────────────────────────────────────
func _start_player_turn() -> void:
	_turn   += 1
	_phase   = Phase.PLAYER_TURN
	_energy  = RunState.unit.base_energy

	_tick_hots()

	var draws := RunState.unit.base_draw - _hand.size()
	for _i in draws:
		_draw_one()

	_update_intent()
	_refresh_ui()
	_log("— Turn %d —" % _turn)

func _on_end_turn() -> void:
	if _phase != Phase.PLAYER_TURN or _awaiting_discard:
		return
	_phase = Phase.ENEMY_TURN
	_end_turn_btn.disabled = true

	# Bleed tick
	if _e_bleed > 0:
		_log("Enemy bleeds for %d." % _e_bleed)
		_apply_damage_to_enemy(_e_bleed, false)
		_e_bleed = max(0, _e_bleed - 1)
		if not _enemy.is_alive():
			_on_combat_victory()
			return

	var attack: Dictionary = _enemy.get_next_attack()
	_enemy.advance_attack()

	if (attack.get("damage", 0) as int) > 0:
		_log("Enemy uses %s!" % attack.get("name", "?"))
		_play_enemy_anim_once("attack", func(): _resolve_enemy_attack(attack))
	else:
		_log("Enemy uses %s." % attack.get("name", "?"))
		await get_tree().create_timer(0.6).timeout
		_update_intent()
		_refresh_ui()
		_start_player_turn()

func _resolve_enemy_attack(attack: Dictionary) -> void:
	var hits:      int = attack.get("hits", 1) as int
	var dmg:       int = attack.get("damage", 0) as int
	var total_dmg: int = 0

	for _i in hits:
		if _p_dodge:
			_p_dodge = false
			_log("Dodged!")
			continue
		if _p_miss_attacks > 0:
			if randf() < _p_miss_chance:
				_log("Missed!")
				_p_miss_attacks -= 1
				if _p_miss_attacks <= 0: _p_miss_chance = 0.0
				continue
			else:
				_p_miss_attacks -= 1
				if _p_miss_attacks <= 0: _p_miss_chance = 0.0

		var hit_dmg := dmg
		if _p_shield > 0:
			var absorbed := mini(_p_shield, hit_dmg)
			_p_shield -= absorbed
			hit_dmg   -= absorbed
		if hit_dmg > 0:
			RunState.unit.take_damage(hit_dmg)
			total_dmg += hit_dmg
			_play_unit_anim_once("hurt")

	if total_dmg > 0:
		_log("Took %d damage." % total_dmg)

	_refresh_ui()

	if not RunState.unit.is_alive():
		_on_combat_defeat()
		return

	_update_intent()
	_start_player_turn()

# ─────────────────────────────────────────────────────────────────────────────
# Card play
# ─────────────────────────────────────────────────────────────────────────────
func _on_card_clicked(card: CardData, hand_idx: int) -> void:
	if _phase != Phase.PLAYER_TURN:
		return

	if _awaiting_discard:
		_hand.remove_at(hand_idx)
		_discard.append(card)
		_awaiting_discard = false
		_energy += 1
		_log("Discarded %s. Gained 1 energy." % card.dname)
		_refresh_hand()
		_refresh_ui()
		return

	if card.cost > _energy:
		_log("Not enough energy.")
		return

	_energy -= card.cost
	_hand.remove_at(hand_idx)

	_play_card(card, false)

	if _next_card_double:
		_next_card_double = false
		_log("%s played again!" % card.dname)
		_play_card(card, true)

	_discard.append(card)
	_refresh_hand()
	_refresh_ui()

func _play_card(card: CardData, _is_echo: bool) -> void:
	var fx: Dictionary = card.effects

	if fx.has("damage"):
		var base_dmg: int  = fx["damage"] as int
		var hits:     int  = fx.get("hits", 1) as int
		if _next_atk_bonus > 0:
			base_dmg += _next_atk_bonus
			_next_atk_bonus = 0
		var crit_thresh: float = (_weapon.crit_chance if _weapon else 0.05) + _next_crit_bonus
		_next_crit_bonus       = 0.0
		var is_crit: bool      = randf() < crit_thresh
		var mult: float        = (_weapon.crit_multiplier if _weapon else 1.5) if is_crit else 1.0
		if is_crit:
			_show_crit()
		_play_unit_anim_once("attack")
		for _h in hits:
			_apply_damage_to_enemy(int(base_dmg * mult), is_crit)
			if not _enemy.is_alive():
				_on_combat_victory()
				return
		_log("%s: %d dmg%s%s" % [
			card.dname, int(base_dmg * mult * hits),
			" ×%d" % hits if hits > 1 else "",
			" CRIT!" if is_crit else ""
		])

	if fx.has("self_damage"):
		RunState.unit.take_damage(fx["self_damage"] as int)
		_log("Took %d self-damage." % fx["self_damage"])
		if not RunState.unit.is_alive():
			_on_combat_defeat()
			return

	if fx.has("heal"):
		RunState.unit.heal(fx["heal"] as int)
		_log("Healed %d HP." % fx["heal"])

	if fx.has("heal_over_time"):
		_p_hots.append({ "amount": fx["heal_over_time"] as int, "turns_left": fx.get("duration", 3) as int })
		_log("Healing %d/turn for %d turns." % [fx["heal_over_time"], fx.get("duration", 3)])

	if fx.has("shield"):
		_p_shield += fx["shield"] as int
		_log("Shield +%d. Total: %d" % [fx["shield"], _p_shield])

	if fx.has("draw"):
		var n := 0
		for _d in (fx["draw"] as int):
			if _draw_one(): n += 1
		if n > 0: _log("Drew %d card%s." % [n, "s" if n > 1 else ""])

	if fx.has("conditional_draw") and fx.has("condition_any_status"):
		if _e_bleed > 0:
			_draw_one()
			_log("Drew 1 (Wild Sense).")

	if fx.has("gain_energy"):
		_energy += fx["gain_energy"] as int
		_log("Gained %d energy." % fx["gain_energy"])

	if fx.has("discard"):
		if _hand.is_empty():
			_energy += 1
			_log("Nothing to discard — gained 1 energy.")
		else:
			_awaiting_discard = true
			_log("Choose a card to discard.")
		return

	if fx.has("dodge_next"):
		_p_dodge = true
		_log("Next attack dodged.")

	if fx.has("next_card_double"):
		_next_card_double = true
		_log("Next card plays twice.")

	if fx.has("next_attack_bonus"):
		_next_atk_bonus += fx["next_attack_bonus"] as int
		_log("Next attack +%d dmg." % fx["next_attack_bonus"])

	if fx.has("next_crit_bonus"):
		_next_crit_bonus += fx["next_crit_bonus"] as float
		_log("+%.0f%% crit on next card." % (fx["next_crit_bonus"] * 100.0))

	if fx.has("bonus_stacks"):
		_bonus_stacks = fx["bonus_stacks"] as int
		_log("Next status +%d stacks." % _bonus_stacks)

	if fx.has("enemy_miss_chance"):
		_p_miss_chance  = fx["enemy_miss_chance"] as float
		_p_miss_attacks = fx.get("miss_attacks", 2) as int
		_log("Enemy next %d attacks: %.0f%% miss." % [_p_miss_attacks, _p_miss_chance * 100])

# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────
func _apply_damage_to_enemy(amount: int, _is_crit: bool) -> void:
	var dmg := amount
	if _e_shield > 0:
		var a := mini(_e_shield, dmg)
		_e_shield -= a
		dmg       -= a
	if dmg > 0:
		_enemy.take_damage(dmg)

func _draw_one() -> bool:
	if _draw_pile.is_empty():
		if _discard.is_empty():
			return false
		_draw_pile = _discard.duplicate()
		_draw_pile.shuffle()
		_discard.clear()
		_log("(Deck reshuffled)")
	_hand.append(_draw_pile.pop_back() as CardData)
	return true

func _tick_hots() -> void:
	var keep: Array = []
	for entry in _p_hots:
		var h := entry as Dictionary
		RunState.unit.heal(h["amount"] as int)
		h["turns_left"] = (h["turns_left"] as int) - 1
		if h["turns_left"] > 0:
			keep.append(h)
		else:
			_log("Healing over time expired.")
	_p_hots = keep

func _update_intent() -> void:
	if _intent_lbl == null:
		return   # UI not built yet — called too early, safe to skip
	if not _enemy.is_alive():
		_intent_lbl.text = ""
		return
	var a:    Dictionary = _enemy.get_next_attack()
	var dmg:  int        = a.get("damage", 0) as int
	var hits: int        = a.get("hits", 1)   as int
	_intent_lbl.text = "%s%s" % [
		a.get("name", "?") as String,
		"  (%d dmg%s)" % [dmg, " ×%d" % hits if hits > 1 else ""] if dmg > 0 else ""
	]

func _show_crit() -> void:
	_crit_lbl.visible = true
	await get_tree().create_timer(0.7).timeout
	_crit_lbl.visible = false

func _log(msg: String) -> void:
	if _log_lbl == null: return
	var lines: Array = _log_lbl.text.split("\n")
	lines.append(msg)
	if lines.size() > 6:
		lines = lines.slice(lines.size() - 6)
	_log_lbl.text = "\n".join(lines)

func _weapon_id_for(tag: String) -> String:
	match tag:
		"claws":         return "basic_claws"
		"shield":        return "basic_shield"
		"orb":           return "basic_orb"
		"dagger":        return "basic_dagger"
		"axe":           return "basic_axe"
		"sword":         return "basic_sword"
		"mace":          return "basic_mace"
		"spear":         return "basic_spear"
		"staff":         return "basic_staff"
		"tome":          return "basic_tome"
		"knuckles":      return "basic_knuckles"
		"poison_dagger": return "poison_dagger"
		_:               return "basic_claws"

# ─────────────────────────────────────────────────────────────────────────────
# Win / Loss
# ─────────────────────────────────────────────────────────────────────────────
func _on_combat_victory() -> void:
	_phase = Phase.GAME_OVER
	_end_turn_btn.disabled = true
	_play_unit_anim_once("attack")
	_log("Victory!")
	await get_tree().create_timer(1.4).timeout
	# Unit walks off screen right before transitioning
	_walk_unit_out_then(func(): NodeRun.on_combat_ended(true))

func _walk_unit_out_then(callback: Callable) -> void:
	if _unit_model == null:
		callback.call()
		return
	var walk_anim := _unit_config.pick_walk() if _unit_config else ""
	if _unit_anim and not walk_anim.is_empty() and _unit_anim.has_animation(walk_anim):
		if _unit_anim.animation_finished.is_connected(_on_idle_loop.bind(_unit_anim)):
			_unit_anim.animation_finished.disconnect(_on_idle_loop.bind(_unit_anim))
		_unit_anim.play(walk_anim)
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_unit_model, "position", Vector3(UNIT_EXIT_POS.x, _unit_floor_y, UNIT_EXIT_POS.z), 1.0)
	tween.tween_callback(callback)

func _on_combat_defeat() -> void:
	_phase = Phase.GAME_OVER
	_end_turn_btn.disabled = true
	_play_unit_anim_once("death")
	_play_enemy_anim_once("attack", Callable())
	_log("Defeated...")
	await get_tree().create_timer(2.0).timeout
	NodeRun.on_combat_ended(false)

# ─────────────────────────────────────────────────────────────────────────────
# UI build
# ─────────────────────────────────────────────────────────────────────────────
func _build_ui() -> void:
	_ui_layer       = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)

	_build_enemy_hud(root)
	_build_player_hud(root)
	_build_hand_area(root)
	_build_bottom_bar(root)
	_build_log(root)
	_build_crit_label(root)

	_refresh_ui()

func _build_enemy_hud(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.set_anchor(SIDE_LEFT, 0.55); panel.set_anchor(SIDE_RIGHT,  0.98)
	panel.set_anchor(SIDE_TOP,  0.02); panel.set_anchor(SIDE_BOTTOM, 0.02)
	panel.set_offset(SIDE_BOTTOM, 110)
	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.05, 0.04, 0.08, 0.88)
	sty.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", sty)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	_enemy_name_lbl = Label.new()
	_enemy_name_lbl.text = _enemy.display_name
	_enemy_name_lbl.add_theme_font_size_override("font_size", 18)
	_enemy_name_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55))
	vbox.add_child(_enemy_name_lbl)

	_intent_lbl = Label.new()
	_intent_lbl.add_theme_font_size_override("font_size", 13)
	_intent_lbl.add_theme_color_override("font_color", Color(0.90, 0.60, 0.60))
	vbox.add_child(_intent_lbl)

	_enemy_hp_bar = ProgressBar.new()
	_enemy_hp_bar.min_value       = 0
	_enemy_hp_bar.max_value       = _enemy.max_hp
	_enemy_hp_bar.value           = _enemy.current_hp
	_enemy_hp_bar.show_percentage = false
	_enemy_hp_bar.custom_minimum_size = Vector2(0, 18)
	var hp_sty := StyleBoxFlat.new()
	hp_sty.bg_color = Color(0.72, 0.18, 0.18)
	hp_sty.set_corner_radius_all(3)
	_enemy_hp_bar.add_theme_stylebox_override("fill", hp_sty)
	vbox.add_child(_enemy_hp_bar)

	_enemy_hp_lbl = Label.new()
	_enemy_hp_lbl.add_theme_font_size_override("font_size", 12)
	_enemy_hp_lbl.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	vbox.add_child(_enemy_hp_lbl)

	_e_status_lbl = Label.new()
	_e_status_lbl.add_theme_font_size_override("font_size", 12)
	_e_status_lbl.add_theme_color_override("font_color", Color(0.90, 0.50, 0.50))
	vbox.add_child(_e_status_lbl)

func _build_player_hud(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.set_anchor(SIDE_LEFT, 0.02); panel.set_anchor(SIDE_RIGHT,  0.40)
	panel.set_anchor(SIDE_TOP,  0.02); panel.set_anchor(SIDE_BOTTOM, 0.02)
	panel.set_offset(SIDE_BOTTOM, 90)
	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.05, 0.07, 0.05, 0.88)
	sty.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", sty)
	root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var name_lbl := Label.new()
	name_lbl.text = RunState.unit.display_name
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.70, 0.92, 0.70))
	vbox.add_child(name_lbl)

	_p_hp_bar = ProgressBar.new()
	_p_hp_bar.min_value       = 0
	_p_hp_bar.max_value       = RunState.unit.max_hp
	_p_hp_bar.value           = RunState.unit.current_hp
	_p_hp_bar.show_percentage = false
	_p_hp_bar.custom_minimum_size = Vector2(0, 18)
	var php_sty := StyleBoxFlat.new()
	php_sty.bg_color = Color(0.22, 0.65, 0.30)
	php_sty.set_corner_radius_all(3)
	_p_hp_bar.add_theme_stylebox_override("fill", php_sty)
	vbox.add_child(_p_hp_bar)

	_p_hp_lbl = Label.new()
	_p_hp_lbl.add_theme_font_size_override("font_size", 12)
	_p_hp_lbl.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	vbox.add_child(_p_hp_lbl)

	_p_status_lbl = Label.new()
	_p_status_lbl.add_theme_font_size_override("font_size", 12)
	_p_status_lbl.add_theme_color_override("font_color", Color(0.55, 0.80, 0.90))
	vbox.add_child(_p_status_lbl)

func _build_hand_area(root: Control) -> void:
	var scroll := ScrollContainer.new()
	scroll.set_anchor(SIDE_LEFT,  0.0);  scroll.set_anchor(SIDE_RIGHT,  1.0)
	scroll.set_anchor(SIDE_TOP,   0.68); scroll.set_anchor(SIDE_BOTTOM, 0.91)
	scroll.vertical_scroll_mode   = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(scroll)

	_hand_container = HBoxContainer.new()
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_container.add_theme_constant_override("separation", 10)
	_hand_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_hand_container)

func _build_bottom_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bar.set_anchor(SIDE_LEFT,  0.0);  bar.set_anchor(SIDE_RIGHT,  1.0)
	bar.set_anchor(SIDE_TOP,   0.91); bar.set_anchor(SIDE_BOTTOM, 1.0)
	var sty := StyleBoxFlat.new()
	sty.bg_color = Color(0.04, 0.04, 0.08, 0.95)
	bar.add_theme_stylebox_override("panel", sty)
	root.add_child(bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",  16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top",   6)
	margin.add_theme_constant_override("margin_bottom",6)
	bar.add_child(margin)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 20)
	margin.add_child(hbox)

	_deck_lbl = Label.new()
	_deck_lbl.add_theme_font_size_override("font_size", 13)
	_deck_lbl.add_theme_color_override("font_color", Color(0.60, 0.60, 0.70))
	hbox.add_child(_deck_lbl)

	_discard_lbl = Label.new()
	_discard_lbl.add_theme_font_size_override("font_size", 13)
	_discard_lbl.add_theme_color_override("font_color", Color(0.60, 0.60, 0.70))
	hbox.add_child(_discard_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	_energy_lbl = Label.new()
	_energy_lbl.add_theme_font_size_override("font_size", 18)
	_energy_lbl.add_theme_color_override("font_color", Color(0.55, 0.80, 1.0))
	hbox.add_child(_energy_lbl)

	_end_turn_btn = Button.new()
	_end_turn_btn.text = "End Turn"
	_end_turn_btn.custom_minimum_size = Vector2(140, 36)
	_end_turn_btn.pressed.connect(_on_end_turn)
	hbox.add_child(_end_turn_btn)

func _build_log(root: Control) -> void:
	_log_lbl = Label.new()
	_log_lbl.set_anchor(SIDE_LEFT,  0.60); _log_lbl.set_anchor(SIDE_RIGHT,  0.98)
	_log_lbl.set_anchor(SIDE_TOP,   0.14); _log_lbl.set_anchor(SIDE_BOTTOM, 0.42)
	_log_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_lbl.add_theme_font_size_override("font_size", 12)
	_log_lbl.add_theme_color_override("font_color", Color(0.52, 0.52, 0.52))
	_log_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_log_lbl)

func _build_crit_label(root: Control) -> void:
	_crit_lbl = Label.new()
	_crit_lbl.text = "CRIT!"
	_crit_lbl.set_anchor(SIDE_LEFT,  0.5); _crit_lbl.set_anchor(SIDE_RIGHT,  0.5)
	_crit_lbl.set_anchor(SIDE_TOP,   0.38); _crit_lbl.set_anchor(SIDE_BOTTOM, 0.38)
	_crit_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crit_lbl.add_theme_font_size_override("font_size", 52)
	_crit_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.10))
	_crit_lbl.visible      = false
	_crit_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crit_lbl)

# ─────────────────────────────────────────────────────────────────────────────
# UI refresh
# ─────────────────────────────────────────────────────────────────────────────
func _refresh_ui() -> void:
	if _enemy_hp_bar == null:
		return   # UI not built yet — safe to skip
	_enemy_hp_bar.max_value = _enemy.max_hp
	_enemy_hp_bar.value     = _enemy.current_hp
	_enemy_hp_lbl.text      = "%d / %d" % [_enemy.current_hp, _enemy.max_hp]

	var ep: Array = []
	if _e_bleed  > 0: ep.append("Bleed %d"  % _e_bleed)
	if _e_shield > 0: ep.append("Shield %d" % _e_shield)
	_e_status_lbl.text = "  ".join(ep)

	_p_hp_bar.max_value = RunState.unit.max_hp
	_p_hp_bar.value     = RunState.unit.current_hp
	_p_hp_lbl.text      = "%d / %d" % [RunState.unit.current_hp, RunState.unit.max_hp]

	var pp: Array = []
	if _p_shield > 0:        pp.append("Shield %d"   % _p_shield)
	if _p_dodge:             pp.append("Dodge")
	if _p_miss_attacks > 0:  pp.append("Miss ×%d"    % _p_miss_attacks)
	if not _p_hots.is_empty():
		var t := 0
		for h in _p_hots: t += (h as Dictionary)["amount"] as int
		pp.append("HoT %d/t" % t)
	if _next_card_double:    pp.append("Double")
	if _next_atk_bonus > 0:  pp.append("+%d Atk"     % _next_atk_bonus)
	if _next_crit_bonus > 0: pp.append("+%.0f%% Crit" % (_next_crit_bonus * 100))
	_p_status_lbl.text = "  ".join(pp)

	_energy_lbl.text  = "⚡ %d / %d" % [_energy, RunState.unit.base_energy]
	_deck_lbl.text    = "Draw %d"    % _draw_pile.size()
	_discard_lbl.text = "Discard %d" % _discard.size()
	_end_turn_btn.disabled = (_phase != Phase.PLAYER_TURN)
	_refresh_hand()

func _refresh_hand() -> void:
	for c in _hand_container.get_children():
		c.queue_free()
	for i in _hand.size():
		_hand_container.add_child(_make_card_widget(_hand[i] as CardData, i))

func _make_card_widget(card: CardData, idx: int) -> Control:
	var rar_col:  Color = RARITY_COLOR.get(card.rarity, Color.WHITE)
	var can_play: bool  = card.cost <= _energy and _phase == Phase.PLAYER_TURN

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(140, 175)

	var sty := StyleBoxFlat.new()
	sty.bg_color     = Color(0.10, 0.10, 0.17) if can_play else Color(0.07, 0.07, 0.12)
	sty.border_color = rar_col if can_play else Color(0.28, 0.28, 0.30)
	sty.set_border_width_all(2)
	sty.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", sty)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)

	var row := HBoxContainer.new()
	vbox.add_child(row)

	var cost_lbl := Label.new()
	cost_lbl.text = " %d " % card.cost
	cost_lbl.add_theme_font_size_override("font_size", 15)
	cost_lbl.add_theme_color_override("font_color",
		Color(1.0, 0.85, 0.30) if can_play else Color(0.40, 0.40, 0.40))
	row.add_child(cost_lbl)

	var name_lbl := Label.new()
	name_lbl.text = card.dname
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color",
		rar_col if can_play else Color(0.35, 0.35, 0.35))
	name_lbl.clip_text = true
	row.add_child(name_lbl)

	var tag_lbl := Label.new()
	tag_lbl.text = card.pool.capitalize()
	tag_lbl.add_theme_font_size_override("font_size", 10)
	tag_lbl.add_theme_color_override("font_color",
		Color(0.45, 0.55, 0.70) if can_play else Color(0.25, 0.25, 0.25))
	vbox.add_child(tag_lbl)

	vbox.add_child(HSeparator.new())

	var desc_lbl := Label.new()
	desc_lbl.text          = card.description
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color",
		Color(0.82, 0.82, 0.82) if can_play else Color(0.32, 0.32, 0.32))
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc_lbl)

	if _awaiting_discard:
		var hint := Label.new()
		hint.text = "Click to discard"
		hint.add_theme_font_size_override("font_size", 10)
		hint.add_theme_color_override("font_color", Color(0.90, 0.45, 0.45))
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(hint)

	if can_play or _awaiting_discard:
		var btn := Button.new()
		btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		btn.flat = true
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.pressed.connect(_on_card_clicked.bind(card, idx))
		panel.add_child(btn)

	return panel
