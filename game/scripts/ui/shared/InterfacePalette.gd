## Couleurs et raretés communes aux interfaces, sans unité de mise en page.
extends RefCounted

const COL_CAMPAIGN_EDGE := Color("#8c7c94")
const COL_CAMPAIGN_EDGE_LIT := Color("#ffad7d")
const COL_CAMPAIGN_TUTORIAL := Color("#a6c79a")
const COL_CAMPAIGN_MINIBOSS := Color("#e6bc78")
const COL_CAMPAIGN_BOSS := Color("#df929c")

## Chemin : le tracé verrouillé reste discret et chaque état garde une forme
## propre (cadenas, numéro, coche) en plus de sa couleur.
const COL_PATH_TRACE := Color("#6b5f6d")
const COL_NODE_LOCKED_BG := Color("#141218")
const COL_NODE_LOCKED_BORDER := Color("#3c3542")
const COL_NODE_LOCKED_TEXT := Color("#726a79")

## ─── Couleurs récurrentes ────────────────────────────────────────────────────
const COL_BG := Color("#101013")
const COL_PANEL_BG := Color("#1b191e")
const COL_SURFACE := Color("#29262e")
const COL_BORDER := Color("#514653")
const COL_TEXT := Color("#eee7e2")
const COL_TEXT_DIM := Color("#bcb2bd")
const COL_ACCENT := Color("#dd6847")
const COL_ACCENT_LIGHT := Color("#ffad7d")
const COL_NEON := Color("#c14cff")
const COL_NEON_PINK := Color("#f0449c")
const COL_INK := Color("#211b18")
const COL_SUCCESS := Color("#a6c79a")
const COL_WARNING := Color("#e6bc78")
const COL_ERROR := Color("#df929c")
const COL_DANGER := Color("#713c49")
const COL_TAB_IDLE := Color("#17151b")
const COL_TAB_BORDER := Color("#493c4d")
const COL_SELECTED := Color("#342438")
## Voile commun aux deux overlays du scénario (dialogue et spotlight). Un seul
## réglage : assez sombre pour détacher la consigne, assez transparent pour que
## le décor et l'action restent lisibles autour de la cible.
const STORY_DIM := Color(0.03, 0.025, 0.05, 0.55)

## Lecture des cartes : le minerai sombre indique la famille, le contour extérieur
## indique la rareté. Un contour unique évite la confusion entre les deux canaux.
const COL_RARITY_COMMON := Color("#bfb7aa")
const COL_RARITY_RARE := Color("#9fd9ff")
const COL_RARITY_EPIC := Color("#d9a8ff")
const COL_RARITY_LEGENDARY := Color("#ffb63b")

## Plateau : le camp appartient à la case, pas au cadre de la carte. Les fonds
## sombres restent assez larges autour des lames pour être lus sur téléphone.
const COL_BOARD_EMPTY_BG := Color("#1b1719")
const COL_BOARD_EMPTY_EDGE := Color("#514852")
const COL_BOARD_HUMAN_BG := Color("#102d4a")
const COL_BOARD_HUMAN_EDGE := Color("#55adff")
const COL_BOARD_AI_BG := Color("#48171f")
const COL_BOARD_AI_EDGE := Color("#ff5f6d")
const COL_BOARD_BLOCKED_BG := Color("#080a0e")
const COL_BOARD_BLOCKED_EDGE := Color("#a44050")
const COL_BOARD_BLOCKED_MARK := Color("#eadfc9")
const COL_BOARD_BLOCKED_SHADOW := Color("#7f2638")
## Alias conservés pour le HUD et les composants existants.
const COL_GOLD := COL_ACCENT
const COL_GOLD_SOFT := COL_BORDER
const COL_PARCHMENT := COL_TEXT
const COL_CRIMSON := COL_DANGER


static func rarity_color(rarity: String) -> Color:
	match rarity.to_lower():
		"rare", "uncommon": return COL_RARITY_RARE
		"epic": return COL_RARITY_EPIC
		"secret": return Color("#ff334d")
		"legendary": return COL_RARITY_LEGENDARY
		_: return COL_RARITY_COMMON
