# card_data.gd
# class_name CardData
# Lives in: res://scripts/data/card_data.gd

class_name CardData
extends Resource

@export var id:          String = ""
@export var dname:       String = ""      # display name — never use "name" (shadows Node.name)
@export var pool:        String = ""      # "global" | "feral" | "claws" | "dagger" | "brute" | "shield" | "magic" | "orb"
@export var cost:        int    = 1
@export var rarity:      String = "common"   # starter | common | uncommon | rare | legendary
@export var description: String = ""
@export var effects:     Dictionary = {}
@export var art_path:    String = ""      # optional: res://assets/cards/<id>.png
@export var is_starter:  bool   = false   # true = cannot be sacrificed at altar, not in loot pools
