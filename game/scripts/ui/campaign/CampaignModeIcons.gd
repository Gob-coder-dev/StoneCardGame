## Source commune des badges de rencontre pour la carte, la fiche et le pile ou face.
extends RefCounted

const ICONS := {
	GameModeRules.MODE_CLASSIC: preload("res://assets/ui/campaign/mode_classic.svg"),
	GameModeRules.MODE_RANDOM: preload("res://assets/ui/campaign/mode_random.svg"),
	GameModeRules.MODE_MIRROR: preload("res://assets/ui/campaign/mode_mirror.svg"),
	GameModeRules.MODE_DRAFT: preload("res://assets/ui/campaign/mode_draft.svg"),
	CampaignNode.FORMAT_MARATHON: preload("res://assets/ui/campaign/mode_marathon.svg"),
}


static func for_node(node: CampaignNode) -> String:
	return CampaignNode.FORMAT_MARATHON if node.is_marathon() else node.game_mode()


static func icon(mode: String) -> Texture2D:
	return ICONS.get(mode, ICONS[GameModeRules.MODE_CLASSIC])


static func label(mode: String) -> String:
	return "Marathon" if mode == CampaignNode.FORMAT_MARATHON else GameModeRules.mode_label(mode)
