## Résout les destinations avant le cache, les transitions et les interceptions de test.
## Les chemins canoniques restent aussi les identifiants historiques des scénarios.
class_name GameRoutes
extends RefCounted

const MAIN_MENU := "res://scenes/menus/MainMenu.tscn"
const LABORATORY := "res://scenes/menus/Laboratory.tscn"
const LABORATORY_INCUBATION := "res://scenes/menus/LaboratoryIncubation.tscn"
const COLLECTION := "res://scenes/menus/CollectionScreen.tscn"
const HOW_TO_PLAY := "res://scenes/menus/HowToPlay.tscn"
const STATS := "res://scenes/menus/Stats.tscn"
const QUESTS := "res://scenes/menus/Quests.tscn"
const CAMPAIGN_MAP := "res://scenes/campaign/CampaignMap.tscn"
const BOSS_CHALLENGES := "res://scenes/menus/BossChallenges.tscn"
const FREE_COMBAT := "res://scenes/menus/FreeCombat.tscn"
const PANTHEON_INSERTION := &"pantheon_insertion"
const CAMPAIGN_PREPARATION := "res://scenes/campaign/CampaignPreparation.tscn"
const PRE_BATTLE := "res://scenes/menus/PreBattle.tscn"
const BOARD := "res://scenes/game/Board.tscn"
const CAMPAIGN_RESULT := "res://scenes/menus/Result.tscn"
const PVP_LOBBY := "res://scenes/menus/PvpLobby.tscn"
const PVP_PREPARATION := "res://scenes/menus/PvpPreparation.tscn"
const PVP_RESULT := "res://scenes/menus/PvpResult.tscn"
const MOBILE := {
	ScreenId.MAIN_MENU: MAIN_MENU,
	ScreenId.LABORATORY: LABORATORY,
	ScreenId.LABORATORY_INCUBATION: LABORATORY_INCUBATION,
	ScreenId.COLLECTION: COLLECTION,
	ScreenId.HOW_TO_PLAY: HOW_TO_PLAY,
	ScreenId.STATS: STATS,
	ScreenId.QUESTS: QUESTS,
	ScreenId.CAMPAIGN_MAP: CAMPAIGN_MAP,
	ScreenId.BOSS_CHALLENGES: BOSS_CHALLENGES,
	ScreenId.FREE_COMBAT: FREE_COMBAT,
	ScreenId.CAMPAIGN_PREPARATION: CAMPAIGN_PREPARATION,
	ScreenId.PRE_BATTLE: PRE_BATTLE,
	ScreenId.BOARD: BOARD,
	ScreenId.CAMPAIGN_RESULT: CAMPAIGN_RESULT,
	ScreenId.PVP_LOBBY: PVP_LOBBY,
	ScreenId.PVP_PREPARATION: PVP_PREPARATION,
	ScreenId.PVP_RESULT: PVP_RESULT,
}

## Ordre commun à la barre mobile, au balayage et au préchargement.
const TABS: Array[String] = [
	ScreenId.LABORATORY, ScreenId.COLLECTION, ScreenId.MAIN_MENU, ScreenId.QUESTS, ScreenId.HOW_TO_PLAY,
]


static func resolve(destination: String, scenes: Dictionary = MOBILE) -> String:
	# Les appelants historiques (scénario, tests) peuvent fournir le chemin canonique.
	if destination.begins_with("res://"):
		return destination
	return scenes.get(destination, "")


static func menu_paths() -> Array[String]:
	var paths: Array[String] = []
	for destination in TABS:
		paths.append(resolve(destination))
	return paths


static func open_laboratory(tree: SceneTree, family: String, lineage: String = "") -> Error:
	tree.set_meta("laboratory_target", {"family": family, "lineage": lineage})
	return go(tree, ScreenId.LABORATORY)


static func go(tree: SceneTree, destination: String) -> Error:
	var scene_path := resolve(destination)
	if tree == null or scene_path.is_empty() or not ResourceLoader.exists(scene_path, "PackedScene"):
		push_error("GameRoutes: scène introuvable '%s'." % destination)
		return ERR_FILE_NOT_FOUND
	var menus := tree.root.get_node_or_null("MenuNavigation")
	if menus != null and menus.navigate_to(scene_path):
		return OK
	if menus != null:
		menus.cancel()
	var error := tree.change_scene_to_file(scene_path)
	if error != OK:
		push_error("GameRoutes: ouverture impossible de '%s' (%s)." % [
			scene_path, error_string(error)])
	return error


## Point d'entrée commun aux contrôleurs testables. Une suite peut injecter un
## changement de scène sans que chaque écran recopie ce branchement.
static func go_with_override(tree: SceneTree, override: Callable,
		destination: String) -> Error:
	if override.is_valid():
		override.call(resolve(destination))
		return OK
	return go(tree, destination)
