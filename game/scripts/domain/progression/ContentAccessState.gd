## Projection immuable des accès de contenu. Les services consommateurs ne
## connaissent ni les boss ni le format de la sauvegarde de campagne.
class_name ContentAccessState
extends RefCounted

var revision: int = 0
var lab_tier: int = 2
var unlocked_gates: Dictionary = {}
var unlocked_rarities: Dictionary = {}


static func build(gates: Dictionary, allowed_rarities: Dictionary,
		value_revision: int, value_lab_tier: int = 2) -> ContentAccessState:
	var state := ContentAccessState.new()
	state.unlocked_gates = gates.duplicate()
	state.unlocked_rarities = allowed_rarities.duplicate()
	state.revision = maxi(0, value_revision)
	state.lab_tier = value_lab_tier
	return state


func has_gate(gate_id: String) -> bool:
	return gate_id == "" or unlocked_gates.has(gate_id)


func allows_rarity(rarity: String) -> bool:
	return unlocked_rarities.has(rarity)


func rarities() -> Array[String]:
	var ordered: Array[String] = []
	for rarity in ["common", "rare", "epic", "legendary"]:
		if unlocked_rarities.has(rarity):
			ordered.append(rarity)
	return ordered


func to_dict() -> Dictionary:
	var gates: Array = unlocked_gates.keys()
	gates.sort()
	return {
		"revision": revision,
		"lab_tier": lab_tier,
		"unlocked_gates": gates,
		"unlocked_rarities": rarities(),
	}
