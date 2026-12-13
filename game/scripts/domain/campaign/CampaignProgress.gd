## CampaignProgress.gd
## Progression sauvegardable de la campagne. La source de vérité est
## l'identifiant du nœud, jamais le dieu ni l'identifiant d'un ancien parcours.
## Aucune donnée de combat temporaire n'entre ici.
class_name CampaignProgress
extends RefCounted

const PROGRESS_VERSION: int = 1
const Integer := preload("res://scripts/domain/IntegerValue.gd")

var campaign_version: int = 0
var completed: Dictionary = {}
var attempts: Dictionary = {}
var last_selected: String = ""
var tutorial_states: Dictionary = {}
## États du scénario (séquence vue, chapitre terminé). Champ additif : une
## sauvegarde antérieure se charge avec un dictionnaire vide.
var story_states: Dictionary = {}
## Palier avant le premier agrandissement du laboratoire encore à montrer.
var pending_laboratory_tier: int = 0
## Position de navigation de la carte uniquement. Ce champ ne participe jamais
## aux règles de déblocage et reste absent des anciennes sauvegardes.
var map_navigation: Dictionary = {}
## Trace de migration : version convertie et statistiques non convertibles
## conservées telles quelles. Le profil d'origine n'est jamais modifié.
var migration: Dictionary = {}


static func supports(source: Dictionary) -> bool:
	return Integer.read(source.get("progress_version", 0)) <= PROGRESS_VERSION


static func is_complete(source: Dictionary) -> bool:
	if not supports(source):
		return true
	return source.get("completed_node_ids") is Array \
		and source.get("attempts_by_node") is Dictionary \
		and source.get("last_selected_node_id") is String \
		and Integer.read(source.get("campaign_version"), -1, -1) >= 0


static func from_dict(source: Dictionary) -> CampaignProgress:
	if not supports(source):
		return null
	var progress := CampaignProgress.new()
	progress.campaign_version = Integer.read(source.get("campaign_version"))
	var raw_completed: Variant = source.get("completed_node_ids", [])
	if raw_completed is Array:
		for value in raw_completed:
			var node_id := str(value)
			if node_id != "":
				progress.completed[node_id] = true
	var raw_attempts: Variant = source.get("attempts_by_node", {})
	if raw_attempts is Dictionary:
		for key in raw_attempts:
			progress.attempts[str(key)] = Integer.read(raw_attempts[key])
	progress.last_selected = str(source.get("last_selected_node_id", ""))
	var raw_tutorials: Variant = source.get("tutorial_states", {})
	if raw_tutorials is Dictionary:
		progress.tutorial_states = (raw_tutorials as Dictionary).duplicate(true)
	var raw_story: Variant = source.get("story_states", {})
	if raw_story is Dictionary:
		progress.story_states = (raw_story as Dictionary).duplicate(true)
	progress.pending_laboratory_tier = Integer.read(source.get("pending_laboratory_tier"))
	var raw_navigation: Variant = source.get("map_navigation", {})
	if raw_navigation is Dictionary and not (raw_navigation as Dictionary).is_empty():
		# JSON relit les nombres en float : normaliser les champs de navigation
		# garde une sérialisation stable entre mémoire et disque.
		var navigation: Dictionary = (raw_navigation as Dictionary).duplicate(true)
		navigation["version"] = Integer.read(navigation.get("version"), 1, 1)
		navigation["anchor_node_id"] = str(navigation.get("anchor_node_id", ""))
		navigation["offset_y"] = _finite_coordinate(navigation.get("offset_y"))
		navigation["scroll_vertical"] = maxf(0.0, _finite_coordinate(navigation.get("scroll_vertical")))
		progress.map_navigation = navigation
	var raw_migration: Variant = source.get("legacy", {})
	if raw_migration is Dictionary:
		progress.migration = (raw_migration as Dictionary).duplicate(true)
	return progress


static func _finite_coordinate(value: Variant) -> float:
	return float(value) if (value is float or value is int) and is_finite(float(value)) else 0.0


func to_dict() -> Dictionary:
	var ids: Array = completed.keys()
	ids.sort()
	return {
		"progress_version": PROGRESS_VERSION,
		"campaign_version": campaign_version,
		"completed_node_ids": ids,
		"attempts_by_node": attempts.duplicate(true),
		"last_selected_node_id": last_selected,
		"tutorial_states": tutorial_states.duplicate(true),
		"story_states": story_states.duplicate(true),
		"pending_laboratory_tier": pending_laboratory_tier,
		"map_navigation": map_navigation.duplicate(true),
		"legacy": migration.duplicate(true),
	}


func duplicate_progress() -> CampaignProgress:
	return CampaignProgress.from_dict(to_dict())


func is_completed(node_id: String) -> bool:
	return completed.has(node_id)


func completed_ids() -> Array:
	var ids: Array = completed.keys()
	ids.sort()
	return ids


func completed_count() -> int:
	return completed.size()


## Renvoie true seulement si l'état a réellement changé. Le service écrit
## ensuite une copie complète : aucune progression n'est validée avant que le
## disque ait accepté la sauvegarde.
func mark_completed(node_id: String) -> bool:
	if node_id == "" or completed.has(node_id):
		return false
	completed[node_id] = true
	return true


func remove_completed(node_id: String) -> void:
	completed.erase(node_id)


func attempts_for(node_id: String) -> int:
	return int(attempts.get(node_id, 0))


## Incrémente et renvoie le numéro de la tentative qui va commencer.
func record_attempt(node_id: String) -> int:
	var next := attempts_for(node_id) + 1
	attempts[node_id] = next
	return next


func set_attempts(node_id: String, value: int) -> void:
	attempts[node_id] = maxi(0, value)


func set_last_selected(node_id: String) -> void:
	last_selected = node_id


func tutorial_state(tutorial_id: String) -> String:
	return str(tutorial_states.get(tutorial_id, "pending"))


func set_tutorial_state(tutorial_id: String, state: String) -> void:
	if tutorial_id == "":
		return
	tutorial_states[tutorial_id] = state


func story_state(key: String) -> bool:
	return bool(story_states.get(key, false))


func set_story_state(key: String, value: bool) -> void:
	if key == "":
		return
	story_states[key] = value


func set_map_navigation(value: Dictionary) -> void:
	map_navigation = value.duplicate(true)


func migration_version() -> int:
	return Integer.read(migration.get("legacy_version"))


func set_migration_version(version: int) -> void:
	migration["legacy_version"] = version
