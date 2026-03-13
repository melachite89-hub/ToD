# enemy_library.gd
# Autoload as "EnemyLibrary"
# No class_name — autoload scripts must not declare class_name.
# Lives in: res://scripts/autoload/enemy_library.gd

extends Node

var _enemies: Dictionary = {}

func _ready() -> void:
	_register_normals()
	_register_elites()
	_register_bosses()

func get_enemy(id: String) -> EnemyData:
	var template: EnemyData = _enemies.get(id, null)
	if template == null:
		push_error("EnemyLibrary: unknown enemy id '%s'" % id)
		return null
	# Return a duplicate so each combat gets a fresh instance
	var e: EnemyData = template.duplicate()
	e.init_for_combat()
	return e

# ── Internal helper ───────────────────────────────────────────────────────────
func _make(id: String, dname: String, hp: int,
		attacks: Array,
		sheet: String = "",
		fw: int = 64, fh: int = 64,
		cols: int = 4, fps: float = 8.0,
		fpr: int = 4,
		elite: bool = false, boss: bool = false) -> void:
	var e              := EnemyData.new()
	e.id               = id
	e.display_name     = dname
	e.max_hp           = hp
	e.attacks          = attacks
	e.sheet_path       = sheet if sheet != "" else "res://assets/enemies/%s.png" % id
	e.frame_w          = fw
	e.frame_h          = fh
	e.sheet_cols       = cols
	e.anim_fps         = fps
	e.frames_per_row   = fpr
	e.is_elite         = elite
	e.is_boss          = boss
	_enemies[id]       = e

# ── Normal enemies ────────────────────────────────────────────────────────────
func _register_normals() -> void:

	_make("skeleton_grunt", "Skeleton Grunt", 35, [
		{ "name": "Bone Strike",  "damage": 8,  "hits": 1, "effects": {} },
		{ "name": "Rattle",       "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Bone Strike",  "damage": 8,  "hits": 1, "effects": {} },
		{ "name": "Double Swing", "damage": 5,  "hits": 2, "effects": {} },
	])

	_make("wolf", "Wolf", 28, [
		{ "name": "Bite",         "damage": 10, "hits": 1, "effects": {} },
		{ "name": "Claw",         "damage": 6,  "hits": 2, "effects": {} },
		{ "name": "Bite",         "damage": 10, "hits": 1, "effects": {} },
		{ "name": "Pounce",       "damage": 14, "hits": 1, "effects": {} },
	])

	_make("brigand", "Brigand", 40, [
		{ "name": "Slash",        "damage": 9,  "hits": 1, "effects": {} },
		{ "name": "Stab",         "damage": 7,  "hits": 1, "effects": {} },
		{ "name": "Slash",        "damage": 9,  "hits": 1, "effects": {} },
		{ "name": "Heavy Blow",   "damage": 15, "hits": 1, "effects": {} },
	])

	_make("stone_golem", "Stone Golem", 55, [
		{ "name": "Pummel",       "damage": 12, "hits": 1, "effects": {} },
		{ "name": "Brace",        "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Pummel",       "damage": 12, "hits": 1, "effects": {} },
		{ "name": "Slam",         "damage": 20, "hits": 1, "effects": {} },
	])

	_make("forest_sprite", "Forest Sprite", 24, [
		{ "name": "Thorn Whip",   "damage": 7,  "hits": 1, "effects": {} },
		{ "name": "Thorn Whip",   "damage": 7,  "hits": 1, "effects": {} },
		{ "name": "Flurry",       "damage": 4,  "hits": 3, "effects": {} },
	])

	_make("ash_cultist", "Ash Cultist", 32, [
		{ "name": "Smite",        "damage": 11, "hits": 1, "effects": {} },
		{ "name": "Pray",         "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Smite",        "damage": 11, "hits": 1, "effects": {} },
		{ "name": "Fervent Strike","damage": 16, "hits": 1, "effects": {} },
	])

# ── Elite enemies ─────────────────────────────────────────────────────────────
func _register_elites() -> void:

	_make("cursed_knight", "Cursed Knight", 80, [
		{ "name": "Cursed Slash",  "damage": 14, "hits": 1, "effects": {} },
		{ "name": "Shield Wall",   "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Cursed Slash",  "damage": 14, "hits": 1, "effects": {} },
		{ "name": "Cleave",        "damage": 10, "hits": 2, "effects": {} },
		{ "name": "Death Blow",    "damage": 24, "hits": 1, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, true)

	_make("stone_colossus", "Stone Colossus", 100, [
		{ "name": "Crush",         "damage": 18, "hits": 1, "effects": {} },
		{ "name": "Fortify",       "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Crush",         "damage": 18, "hits": 1, "effects": {} },
		{ "name": "Quake",         "damage": 12, "hits": 2, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, true)

	_make("veil_stalker", "Veil Stalker", 70, [
		{ "name": "Shadow Strike", "damage": 12, "hits": 1, "effects": {} },
		{ "name": "Vanish",        "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Ambush",        "damage": 20, "hits": 1, "effects": {} },
		{ "name": "Shadow Strike", "damage": 12, "hits": 1, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, true)

	_make("ash_brute", "Ash Brute", 90, [
		{ "name": "Ash Fist",      "damage": 16, "hits": 1, "effects": {} },
		{ "name": "Ash Fist",      "damage": 16, "hits": 1, "effects": {} },
		{ "name": "Smash",         "damage": 26, "hits": 1, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, true)

# ── Boss enemies ──────────────────────────────────────────────────────────────
func _register_bosses() -> void:

	_make("aurens_light_commander", "Commander Vael", 140, [
		{ "name": "Holy Blade",    "damage": 16, "hits": 1, "effects": {} },
		{ "name": "Shield of Faith","damage": 0, "hits": 1, "effects": {} },
		{ "name": "Holy Blade",    "damage": 16, "hits": 1, "effects": {} },
		{ "name": "Judgement",     "damage": 28, "hits": 1, "effects": {} },
		{ "name": "Smite",         "damage": 12, "hits": 2, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, false, true)

	_make("duskveil_shade", "Shade of Dusk", 120, [
		{ "name": "Void Claw",     "damage": 14, "hits": 1, "effects": {} },
		{ "name": "Veil Step",     "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Drain",         "damage": 18, "hits": 1, "effects": {} },
		{ "name": "Void Claw",     "damage": 14, "hits": 1, "effects": {} },
		{ "name": "Eclipse",       "damage": 10, "hits": 3, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, false, true)

	_make("mirewood_elder", "Elder Root", 150, [
		{ "name": "Root Slam",     "damage": 15, "hits": 1, "effects": {} },
		{ "name": "Overgrowth",    "damage": 0,  "hits": 1, "effects": {} },
		{ "name": "Root Slam",     "damage": 15, "hits": 1, "effects": {} },
		{ "name": "Spore Burst",   "damage": 8,  "hits": 3, "effects": {} },
		{ "name": "Ancient Wrath", "damage": 30, "hits": 1, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, false, true)

	_make("ashlands_herald", "Herald of Ash", 130, [
		{ "name": "Ash Strike",    "damage": 18, "hits": 1, "effects": {} },
		{ "name": "Ember Wave",    "damage": 8,  "hits": 2, "effects": {} },
		{ "name": "Ash Strike",    "damage": 18, "hits": 1, "effects": {} },
		{ "name": "Immolate",      "damage": 35, "hits": 1, "effects": {} },
	], "", 64, 64, 4, 8.0, 4, false, true)
