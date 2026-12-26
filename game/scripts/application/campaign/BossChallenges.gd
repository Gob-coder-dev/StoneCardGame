## Déblocage du Panthéon après le marathon et préparation des duels.
extends RefCounted

const Encoder := preload("res://scripts/ai/neural/RLObservationEncoder.gd")
const NeuralBoss := preload("res://scripts/ai/neural/NeuralAI.gd")
const BOSS_PATH := "res://data/bosses/%s.sspolicy"
const SERIES := SeriesRules.SERIES_FT3
const PREVIEW_SETTING := "beastpact/extra_content/preview"
const PILOT_SETTING := "beastpact/extra_content/allow_pilot_policies"
const REVEAL_STATE := "extra_content:revealed"

static var preview_seen := false


static func preview_enabled() -> bool:
	return bool(ProjectSettings.get_setting(PREVIEW_SETTING, false))


static func unlocked(service: CampaignService) -> bool:
	return service != null and service.is_ready() and service.is_completed(service.graph().final_node_id)


static func available() -> bool:
	return unlocked(CampaignContext.get_service()) or preview_enabled()


## Le catalogue évolue indépendamment du format d'observation des modèles.
## Ne jamais étendre l'encodeur à partir des données d'affichage.
static func supports_god(id: String) -> bool:
	return id in Encoder.GODS and id in Encoder.AFFINITIES \
		and DivineCatalog.ids(DivineCatalog.PANTHEON).has(id)


static func deck_problem() -> String:
	var deck := PlayerData.get_active_deck()
	var player := PlayerData.player_god_id
	if player != "" and not supports_god(player):
		return "Ce dieu ne participe pas encore au Panthéon."
	if not DeckRules.is_deck_valid(MonsterLoader, deck, player):
		return "Complétez votre deck dans le bestiaire avant de lancer un défi."
	if player != "" and DeckRules.affinity_count(MonsterLoader, deck, player) == 0:
		var god := MonsterLoader.get_god(player)
		return "Pour combattre avec %s, ajoutez au moins une carte de sa famille (%s) à votre deck." % [
			god["name"], god["family_name"]]
	return ""


## La présence de la clé suffit, y compris pour une victoire Sans dieu.
static func revealed_deck(god_id: String) -> Array:
	if not available() or not supports_god(god_id) \
			or not PlayerData.pantheon_results().has(god_id):
		return []
	var deck := NeuralBoss.preview_deck(BOSS_PATH % god_id, god_id)
	return deck if DeckRules.is_deck_valid(MonsterLoader, deck, god_id) else []


static func begin(god_id: String) -> String:
	if not available():
		return "Remportez le marathon du Pr. Stone pour débloquer ces défis."
	var god := MonsterLoader.get_god(god_id)
	if god.is_empty() or not supports_god(god_id):
		return "Dieu inconnu."
	var problem := deck_problem()
	if not problem.is_empty():
		return problem
	var deck := PlayerData.get_active_deck()
	var path := BOSS_PATH % god_id
	if not FileAccess.file_exists(path):
		return "Le modèle de %s est absent." % god["name"]
	# Les défis acceptent un entraînement antérieur tant que le modèle peut être exécuté.
	var require_validated := not bool(ProjectSettings.get_setting(PILOT_SETTING, false))
	var policy := NeuralBoss.new(path, require_validated, false)
	var boss_deck := policy.deck_for(god_id)
	if boss_deck.is_empty():
		return "Le modèle de %s ne peut pas être chargé pour ce défi." % god["name"]
	var deck_validation := DeckRules.validate_deck(MonsterLoader, boss_deck, true, god_id)
	if not bool(deck_validation["valid"]):
		return "Le deck de %s est invalide. %s" % [god["name"], deck_validation["reason"]]
	var opponent := {
		"id": "challenge_%s" % god_id,
		"name": god["name"],
		"god_id": god_id,
		"deck": boss_deck,
	}
	var session := CampaignModeSession.new()
	var prepared := session.configure({
		"mode": GameModeRules.MODE_CLASSIC,
		"power_tier": CardPowerTierRules.MAX_TIER,
		"series": SERIES,
	}, {"god_id": PlayerData.player_god_id, "deck": deck}, opponent, randi())
	if not bool(prepared["ok"]) or not session.confirm_local():
		return str(prepared.get("reason", "Le défi n’a pas pu être préparé."))
	BattleContext.clear_campaign_node()
	BattleContext.select_opponent(opponent)
	BattleContext.install_mode_session(session)
	BattleContext.challenge_ai = policy
	BattleContext.forced_first_player = GameState.PLAYER_NONE
	return ""
