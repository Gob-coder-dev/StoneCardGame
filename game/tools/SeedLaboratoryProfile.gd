## Produit un profil de test du laboratoire avec le deck requis par le tutoriel.
extends Node

const Codec := preload("res://scripts/data/PlayerSaveCodec.gd")
const Storage := preload("res://scripts/data/PlayerSaveStorage.gd")
const TestProfile := preload("res://scripts/data/LaboratoryTestProfile.gd")


func _ready() -> void:
	var service := CampaignContext.get_service()
	if not OS.has_feature("editor") or not service.is_ready() \
			or FileAccess.file_exists(PlayerData.SAVE_PATH):
		push_error("Utilisez le générateur du profil laboratoire dans un dossier utilisateur vide.")
		Audio.quit_game(1)
		return
	var raw := Codec.starter_profile()
	var inventory := PlayerInventory.from_dict(raw["inventory"])
	for family in PlayerInventory.family_ids():
		inventory.souls[family] = 100000
		if family != "neutral":
			inventory.unlock_god(family)
	raw["inventory"] = inventory.to_dict()
	var progress := CampaignProgress.new()
	progress.campaign_version = service.graph().campaign_version
	var error := Storage.write(PlayerData.SAVE_PATH, raw)
	if error == OK:
		error = CampaignProgressStore.new().save(progress)
	if error == OK:
		var marker := FileAccess.open(TestProfile.MARKER, FileAccess.WRITE)
		if marker == null:
			error = FileAccess.get_open_error()
		else:
			marker.store_string("Beastpact — profil de test du laboratoire\n")
			error = marker.get_error()
			marker.close()
	if error == OK:
		print("LABORATORY_TEST_PROFILE ", ProjectSettings.globalize_path("user://"))
	else:
		push_error("Écriture du profil de test impossible (%s)." % error_string(error))
	Audio.quit_game(0 if error == OK else 1)
