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
	_check_laboratory_reveal(CampaignGraph.build(content["definition"]))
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

func _check_laboratory_reveal(graph: CampaignGraph) -> void:
	var path := "user://test_lab_reveal_%d.json" % Time.get_ticks_usec()
	var store := CampaignProgressStore.new(path)
	var progress := CampaignProgress.new()
	progress.campaign_version = graph.campaign_version
	var service := CampaignService.new(graph, progress, store)
	_check(service.complete_node("r04_gate") == OK and service.pending_laboratory_upgrade() == 2,
		"la première victoire à la Porte des Fontes réserve la révélation du labo 1 → 2")
	var saved := store.load_progress()
	service = CampaignService.new(graph, saved, store)
	_check(service.pending_laboratory_upgrade() == 2,
		"la révélation du laboratoire survit au redémarrage")
	_check(service.acknowledge_laboratory_upgrade(4) == ERR_INVALID_PARAMETER
		and service.pending_laboratory_upgrade() == 2,
		"une autre puissance ne peut pas effacer une révélation en attente")
	_check(service.acknowledge_laboratory_upgrade(3) == OK
		and store.load_progress().pending_laboratory_tier == 0,
		"la fin de la révélation est sauvegardée")
	_check(service.complete_node("r04_gate") == OK and service.pending_laboratory_upgrade() == 0,
		"une revanche ne relance pas la révélation")
	_check(service.complete_node("r07_gate") == OK and service.pending_laboratory_upgrade() == 3,
		"la seconde victoire réserve la révélation du labo 2 → 3")

	var backlog := CampaignService.new(graph, progress, store)
	var first := backlog.complete_node("r04_gate")
	var second := backlog.complete_node("r07_gate")
	_check(first == OK and second == OK and backlog.pending_laboratory_upgrade() == 2
		and backlog.acknowledge_laboratory_upgrade(4) == OK
		and store.load_progress().pending_laboratory_tier == 0,
		"deux améliorations consécutives produisent une seule révélation de la puissance finale")

	var legacy := progress.to_dict()
	legacy.erase("pending_laboratory_tier")
	legacy["completed_node_ids"] = ["r04_gate", "r07_gate"]
	var old_profile := CampaignService.new(graph, CampaignProgress.from_dict(legacy), store)
	_check(old_profile.pending_laboratory_upgrade() == 0,
		"une sauvegarde avancée créée avant la mise à jour ne déclenche pas d'animation rétroactive")
	DirAccess.remove_absolute(path)
