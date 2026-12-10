## Autorise les raccourcis du profil local uniquement avec l’exécutable de l’éditeur.
extends RefCounted

const MARKER := "user://laboratory-test-profile"


static func enabled() -> bool:
	return OS.has_feature("editor") and FileAccess.file_exists(MARKER)
