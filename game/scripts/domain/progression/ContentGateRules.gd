## Résolution pure des accès à partir des identifiants de niveaux terminés.
class_name ContentGateRules
extends RefCounted

const AccessState := preload("res://scripts/domain/progression/ContentAccessState.gd")


static func resolve(config: Dictionary, completed: Dictionary) -> ContentAccessState:
	var rarities := {}
	for value in config.get("default_rarities", []):
		rarities[str(value)] = true
	var gates := {}
	var revision := 0
	var lab_tier := int(config.get("default_lab_tier", 2))
	for raw in config.get("gates", []):
		if not raw is Dictionary:
			continue
		var gate_definition: Dictionary = raw
		var required := str(gate_definition.get("required_campaign_node", ""))
		if required == "" or not bool(completed.get(required, false)):
			continue
		var gate_id := str(gate_definition.get("id", ""))
		if gate_id != "":
			gates[gate_id] = true
			revision += 1
		lab_tier = maxi(lab_tier, int(gate_definition.get("lab_tier", lab_tier)))
		for rarity in gate_definition.get("unlocked_rarities", []):
			rarities[str(rarity)] = true
	return AccessState.build(gates, rarities, revision, lab_tier)


static func gate(config: Dictionary, gate_id: String) -> Dictionary:
	for raw in config.get("gates", []):
		if raw is Dictionary and str(raw.get("id", "")) == gate_id:
			return (raw as Dictionary).duplicate(true)
	return {}
