# rest_screen.gd
# Attach to RestScreen in res://scenes/hub/rest_screen.tscn
# Lives in: res://scripts/hub/rest_screen.gd

extends Control

@onready var header_label:         Label        = $VBoxContainer/HeaderLabel
@onready var heal_label:           Label        = $VBoxContainer/HealLabel
@onready var card_list:            VBoxContainer = $VBoxContainer/ScrollContainer/CardList
@onready var rest_button:          Button        = $VBoxContainer/RestButton
@onready var confirm_remove_button:Button        = $VBoxContainer/ConfirmRemoveButton

var _selected_card_id: String = ""

func _ready() -> void:
	var heal_amount := int(RunState.unit.max_hp * 0.30)
	var new_hp      := min(RunState.unit.max_hp, RunState.unit.current_hp + heal_amount)

	header_label.text = "Rest — %s" % RunState.destination_name
	heal_label.text   = "You will heal %d HP  (%d → %d)" % [
		heal_amount, RunState.unit.current_hp, new_hp
	]

	rest_button.pressed.connect(_on_rest_only)
	confirm_remove_button.pressed.connect(_on_rest_with_remove)

	_populate_deck()

func _populate_deck() -> void:
	for child in card_list.get_children():
		child.queue_free()

	for card in RunState.deck:
		var btn := Button.new()
		btn.text             = "[%d] %s — %s" % [card.cost, card.dname, card.description]
		btn.toggle_mode      = true
		btn.pressed.connect(_on_card_selected.bind(card.id, btn))
		card_list.add_child(btn)

func _on_card_selected(card_id: String, btn: Button) -> void:
	# Deselect all others
	for child in card_list.get_children():
		if child != btn:
			child.button_pressed = false

	if btn.button_pressed:
		_selected_card_id              = card_id
		confirm_remove_button.disabled = false
	else:
		_selected_card_id              = ""
		confirm_remove_button.disabled = true

func _on_rest_only() -> void:
	NodeRun.on_rest_done("")

func _on_rest_with_remove() -> void:
	NodeRun.on_rest_done(_selected_card_id)
