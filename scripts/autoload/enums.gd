# enums.gd
# Autoload as "Enums" — must be FIRST in autoload list.
# No class_name here — autoloads must not declare class_name.
# Lives in: res://scripts/autoload/enums.gd

extends Node

enum UnitClass {
	FERAL,
	BRUTE,
	MAGIC,
	BERSERKER,    # Feral > Brute
	HEXBLADE,     # Feral > Magic
	SAVAGE,       # Brute > Feral
	SPELLBREAKER, # Brute > Magic
	SPELLBLADE,   # Magic > Feral
	BATTLEMAGE    # Magic > Brute
}

enum WeaponType {
	CLAWS,
	SHIELD,
	ORB,
	DAGGER,
	SWORD,
	AXE,
	MACE,
	SPEAR,
	STAFF,
	TOME,
	KNUCKLES,
	POISON_DAGGER
}

enum NodeType {
	BATTLE,
	ELITE,
	BOSS,
	REST,
	CHEST,
	MERCHANT,
	EVENT
}

enum EffectType {
	DAMAGE,
	BLOCK,
	SHIELD_STACK,
	HEAL,
	DRAW,
	APPLY_BLEED,
	APPLY_POISON,
	APPLY_WEAK,
	APPLY_STUN,
	GRANT_DODGE,
	GRANT_SPELL_SHIELD,
	GRANT_WEAPON_COAT,
	GRANT_IN_THE_ZONE,
	GRANT_WARCRY,
	GRANT_PREPARE,
	GRANT_CATALYSE,
	GRANT_MEDITATE,
	GRANT_EXPOSE,
	CLEANSE,
	BLOOD_AND_IRON,
	IMMOVABLE_CONVERT,
	ECHO,
	DAMAGE_IF_LOW_HP,
	VENOM_BURST,
	PRESERVATION,
	CORRODE,
	DOUBLING_TOXIN,
	OVERLOAD_DAMAGE
}

# Destination IDs are plain strings (e.g. "kingdom_aurens_light")
# This enum is intentionally removed — destinations are dynamic string IDs.

enum RunResult {
	VICTORY,
	DEFEAT
}
