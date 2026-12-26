## Dimensions de référence du canevas portrait 1080 × 1920.
extends "res://scripts/ui/shared/InterfacePalette.gd"

const COLLECTION_COLUMNS := 3
const COLLECTION_GAP := 18
const LAB_CARD_COLUMNS := 3
const GOD_OPTION_PORTRAIT := 198
const GOD_OPTION_NAME := 31
const GOD_OPTION_FAMILY := 24

## ─── Marges & espacements (en pixels du canevas 1080 de large) ───────────────
const MARGIN_SCREEN: int = 48      ## marge entre le contenu et le bord d'écran
const GAP_LARGE: int = 40          ## entre grandes sections
const GAP_MEDIUM: int = 28         ## entre éléments d'une section
const GAP_SMALL: int = 16          ## entre éléments proches

## Distance commune aux appuis et au défilement, dans le canevas 1080×1920.
const TOUCH_SLOP: int = 18
const CARD_HOLD_SECONDS := 0.45

## ─── Tailles de police ───────────────────────────────────────────────────────
const FONT_TITLE: int = 64         ## titres d'écran (MON DECK, etc.)
const FONT_SUBTITLE: int = 44      ## sous-titres
const FONT_BODY: int = 36          ## texte courant
const FONT_SMALL: int = 30         ## texte secondaire
const FONT_SCORE: int = 60         ## gros chiffres (scores)
const FONT_BANNER: int = 38        ## bandeau de tour

## ─── HUD de combat ───────────────────────────────────────────────────────────
const HUD_PLATE_HEIGHT: int = 150  ## hauteur minimale des plaques joueur / adversaire
const HUD_CENTER_WIDTH: int = 90   ## zone fixe du symbole central
const HUD_BANNER_WIDTH: int = 520  ## empêche le texte de tour de se replier à 0 px
const FONT_HUD_CENTER: int = 56    ## flèche du joueur actif ou « VS »

## ─── Disposition et tailles des cartes ──────────────────────────────────────
const DECK_COLUMNS: int = 4
const CARD_HAND: int = 220
const CARD_REPLACEMENT: int = 220  ## Indépendante de la taille des cartes en main.
const CARD_DECK: int = 200
const CARD_COLLECTION: int = 300
## Plafonds des grilles PVP : elles remplissent la largeur du téléphone sans
## devenir démesurées sur tablette. Les valeurs restent dans le canevas 1080.
const PVP_NARROW_WIDTH: int = 760
const PVP_LOCAL_CARD_MAX: int = 460
const PVP_OPPONENT_CARD_MAX: int = 240
const PVP_FINAL_CARD_MAX: int = 340
const PVP_DRAFT_CARD_MAX: int = 240
## Une tablette portrait est plus large mais moins haute relativement. Ses
## plafonds de draft sont donc plus bas afin de garder les trois sections dans
## le même écran au lieu d'agrandir aveuglément depuis la largeur.
const PVP_TABLET_ASPECT: float = 0.58
const PVP_TABLET_LOCAL_CARD_MAX: int = 340
const PVP_TABLET_OPPONENT_CARD_MAX: int = 200
const PVP_TABLET_DRAFT_CARD_MAX: int = 190
const CARD_PREVIEW_EDGE_MARGIN: float = 0.06
const CARD_PREVIEW_POWER_BADGE_SCALE: float = 2.0
const CARD_DECK_EDGE_MARGIN: float = 0.04
const DECK_CARD_GAP: int = 40
const CARD_NAME_MAX_FONT_SIZE: int = 64
const CARD_COST_MAX_FONT_SIZE: int = 96

## ─── Boutons ─────────────────────────────────────────────────────────────────
const BUTTON_HEIGHT: int = 120     ## hauteur standard d'un bouton
const BUTTON_WIDTH: int = 640      ## largeur standard d'un bouton de menu
const NUMBERED_BUTTON_SIZE := Vector2(128, 112)
const HOME_PORTRAIT_MIN_HEIGHT: float = 300.0
const HOME_PORTRAIT_MAX_HEIGHT: float = 620.0
const HOME_IDENTITY_HEIGHT: float = 470.0
const HOME_IDENTITY_LIFT: float = 28.0  ## remonte le nom et les commandes au-dessus de la barre
const GOD_DECK_PANEL_HEIGHT: int = 310
const GOD_DECK_PORTRAIT_WIDTH: int = 470
const LAB_FAMILY_COLUMNS := 4
const GOD_DRAWER_TILE_HEIGHT: int = 300
const GOD_PREBATTLE_PORTRAIT_SIZE := Vector2(280, 270)
const GOD_HUD_PORTRAIT_SIZE := Vector2(104, 104)

## ─── Rencontres : grille des dieux et chemin des niveaux ────────────────────
const GOD_TILE_HEIGHT: int = 430          ## case d'un dieu, portrait compris
const GOD_TILE_PORTRAIT_HEIGHT: int = 286
const GOD_TILE_NEUTRAL_HEIGHT: int = 430  ## ligne dédiée à Pr.Stone, portrait compris
const PATH_NODE_SIZE: int = 148
const PATH_STEP: int = 236                ## écart vertical entre deux ronds
const PATH_SWING: float = 208.0           ## amplitude horizontale du serpentin
const PATH_TOP_PAD: int = 214
const PATH_BOTTOM_PAD: int = 130
const PATH_CHAPTER_LABEL_HEIGHT: int = 56

## ─── Carte de campagne unifiée ─────────────────────────────────────────────
## Positions logiques sur une largeur de référence de 1080 ; la hauteur est
## fournie par les données. La carte entière partage un seul facteur d'échelle.
const CAMPAIGN_MAP_WIDTH: float = 1080.0
const MapGeometry := preload("res://scripts/domain/campaign/CampaignMapGeometry.gd")
const CAMPAIGN_NODE_SIZE: int = MapGeometry.NODE_DIAMETER
const CAMPAIGN_NODE_MIN_DISTANCE: float = 120.0
const CAMPAIGN_BOTTOM_PAD: float = 180.0
const CAMPAIGN_TOP_PAD: float = 120.0
