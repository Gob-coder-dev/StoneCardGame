## Autorise les raccourcis du profil local uniquement avec l’exécutable de l’éditeur.
extends RefCounted

const MARKER := "user://laboratory-test-profile"
const CAMPAIGN_ONLY := "campaign-only"


static func enabled() -> bool:
	return OS.has_feature("editor") and FileAccess.file_exists(MARKER)


static func bypasses_content_gates() -> bool:
	return enabled() and FileAccess.get_file_as_string(MARKER).strip_edges() != CAMPAIGN_ONLY
