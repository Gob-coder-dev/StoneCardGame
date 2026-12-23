## Noms canoniques des scènes qui composent la boucle de jeu.
##
## Les contrôleurs ne recopient plus de chemins `res://` : une scène renommée
## ne demande qu'une modification ici. `go()` centralise aussi le diagnostic
## d'un changement de scène impossible au lieu de laisser une erreur muette.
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
const MAIN_MENUS: Array[String] = [LABORATORY, COLLECTION, MAIN_MENU, QUESTS, HOW_TO_PLAY]


static func open_laboratory(tree: SceneTree, family: String, lineage: String = "") -> Error:
	tree.set_meta("laboratory_target", {"family": family, "lineage": lineage})
	return go(tree, LABORATORY)


static func go(tree: SceneTree, scene_path: String) -> Error:
	if tree == null or scene_path.is_empty() or not ResourceLoader.exists(scene_path, "PackedScene"):
		push_error("GameRoutes: scène introuvable '%s'." % scene_path)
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
		scene_path: String) -> Error:
	if override.is_valid():
		override.call(scene_path)
		return OK
	return go(tree, scene_path)
