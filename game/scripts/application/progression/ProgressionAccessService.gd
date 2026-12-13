## Façade applicative des accès globaux. Elle traduit la progression de
## campagne en une projection stable consommée par l'économie et les quêtes.
class_name ProgressionAccessService
extends RefCounted

const TestProfile := preload("res://scripts/data/LaboratoryTestProfile.gd")
const Config := preload("res://scripts/data/progression/ContentGateConfig.gd")
const Rules := preload("res://scripts/domain/progression/ContentGateRules.gd")
const AccessState := preload("res://scripts/domain/progression/ContentAccessState.gd")

var _campaign_service: Variant = null


func _init(campaign_service: Variant = null) -> void:
	_campaign_service = campaign_service


func state(preview: bool = false) -> ContentAccessState:
	var config := Config.get_config()
	if preview and _campaign_service == null:
		var preview_completed: Dictionary = CampaignContext.preview_completed_nodes()
		if TestProfile.bypasses_content_gates():
			_open_test_gates(config, preview_completed)
		return Rules.resolve(config, preview_completed)
	var completed := {}
	var service: Variant = _campaign_service if _campaign_service != null else CampaignContext.get_service()
	if service is CampaignService and service.is_ready():
		completed = service.completed_nodes()
		if service.laboratory_test_profile() and TestProfile.bypasses_content_gates():
			_open_test_gates(config, completed)
	return Rules.resolve(config, completed)


static func _open_test_gates(config: Dictionary, completed: Dictionary) -> void:
	for gate in config.get("gates", []):
		completed[str(gate["required_campaign_node"])] = true


func is_gate_unlocked(gate_id: String) -> bool:
	return state().has_gate(gate_id)


func is_rarity_unlocked(rarity: String) -> bool:
	return state().allows_rarity(rarity)


func gate_definition(gate_id: String) -> Dictionary:
	return Rules.gate(Config.get_config(), gate_id)


func locked_reason(gate_id: String, access: ContentAccessState = null) -> String:
	if gate_id == "":
		return ""
	if access == null:
		access = state()
	if access.has_gate(gate_id):
		return ""
	var definition := gate_definition(gate_id)
	var label := str(definition.get("label", "ce contenu"))
	return "%s sera débloqué après un boss de campagne." % label
