# card_loot.gd
# Attach to CardLoot in res://scenes/hub/card_loot.tscn
# Lives in: res://scripts/hub/card_loot.gd
#
# Presents 3 random non-starter cards from the accessible pool.
# Player picks one or skips.

extends Control

const CHOICES := 3

@onready var header_label: Label         = $VBoxContainer/HeaderLabel
@onready var card_grid:    HBoxContainer = $VBoxContainer/CardGrid
@onready var skip_button:  Button        = $VBoxContainer/SkipButton

func _ready() -> void:
	header_label.text = "Choose a Card to Add to Your Deck"
	skip_button.text  = "Skip — Take Nothing"
	skip_button.pressed.connect(_on_skip)
	_populate_cards()

func _populate_cards() -> void:
	var ctag := _class_tag_from_unit()
	var wtag := RunState.unit.equipped_weapon_tag

	# Build pool from class + weapon + global pools, exclude starters
	var pool: Array = []
	for pool_id in [ctag, wtag, "global"]:
		for card in CardLibrary.get_pool(pool_id):
			if card.rarity != "starter":
				pool.append(card)

	pool.shuffle()
	var choices: Array = pool.slice(0, CHOICES)

	for card in choices:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(180, 220)
		btn.autowrap_mode       = TextServer.AUTOWRAP_WORD
		btn.text = "[%d Energy]\n%s\n\n%s\n(%s)" % [
			card.cost,
			card.dname,
			card.description,
			card.rarity
		]
		btn.pressed.connect(_on_pick.bind(card))
		card_grid.add_child(btn)

func _class_tag_from_unit() -> String:
	match RunState.unit.unit_class:
		Enums.UnitClass.FERAL:  return "feral"
		Enums.UnitClass.BRUTE:  return "brute"
		Enums.UnitClass.MAGIC:  return "magic"
		_:                      return "feral"

func _on_pick(card: CardData) -> void:
	NodeRun.on_card_loot_done(card)

func _on_skip() -> void:
	NodeRun.on_card_loot_done(null)
