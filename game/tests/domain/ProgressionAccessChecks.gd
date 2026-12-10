## Contrats des jalons globaux : les raretes, Rituels et validateurs partagent
## la meme projection issue de la progression de campagne.
extends "res://tests/support/CombatTestSuite.gd"

const GateConfig := preload("res://scripts/data/progression/ContentGateConfig.gd")
const GateRules := preload("res://scripts/domain/progression/ContentGateRules.gd")
const ContentLoader := preload("res://scripts/data/campaign/CampaignContentLoader.gd")
const ProgressionValidator := preload("res://scripts/application/campaign/CampaignProgressionValidator.gd")


func run() -> void:
	var config := GateConfig.get_config()
	_check(GateConfig.problems(config).is_empty(),
		"progression : les jalons globaux sont valides")
	var initial := GateRules.resolve(config, {})
	var epic := GateRules.resolve(config, {"r04_gate": true})
	var legendary := GateRules.resolve(config, {"r04_gate": true, "r07_gate": true})
	_check(initial.rarities() == ["common", "rare"] and initial.revision == 0,
		"progression : le nouveau joueur ne voit que communes et rares")
	_check(epic.rarities() == ["common", "rare", "epic"] and epic.revision == 1,
		"progression : la Porte des Fontes ouvre les cartes epiques")
	_check(legendary.rarities() == ["common", "rare", "epic", "legendary"] \
		and legendary.revision == 2,
		"progression : la Cloche de Seve ouvre les cartes legendaires")

	_check(initial.lab_tier == 2 and epic.lab_tier == 3 and legendary.lab_tier == 4,
		"les pièces font progresser toutes les sections du laboratoire")
	var content := ContentLoader.read()
	_check(bool(content.get("ok", false)) \
		and ProgressionValidator.problems(content.get("definition", {})).is_empty(),
		"progression : les deux boss-jalons sont incontournables et la courbe est valide")
	var inverted: Dictionary = (content.get("definition", {}) as Dictionary).duplicate(true)
	for raw_node in inverted.get("nodes", []):
		if raw_node is Dictionary and str(raw_node.get("id", "")) == "boss_required_gate":
			raw_node["encounter"]["ai_profile"]["precision"] = 0.10
			break
	var inversion_detected := false
	for problem in ProgressionValidator.problems(inverted):
		if str(problem).contains("moins exigeant"):
			inversion_detected = true
			break
	_check(inversion_detected,
		"progression : une approche plus difficile que son boss est refusée")
