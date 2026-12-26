# Ajouter du contenu et réutiliser les interfaces

Le projet garde un seul point d’entrée, le menu mobile. Les scènes, les chemins
de scénario, les dimensions de référence et le profil de sauvegarde v16 restent
ceux de la version Android. Il n’y a pas encore de sélection de plateforme.

## Ajouter une famille qui utilise des pouvoirs existants

1. Ajouter le dieu à [gods.json](../data/gods.json) avec un identifiant unique,
   le nom, le titre, la famille, la description, la couleur et le portrait.
   Cet identifiant sert aussi de clé aux decks et aux soldes. Le conserver après publication.
2. Ajouter son fichier de lignées à [monsters/manifest.json](../data/monsters/manifest.json).
   L’identifiant du manifeste, le champ `family_id` du fichier et le champ
   `god_id` des lignées doivent être identiques. Chaque forme a son propre
   identifiant et son illustration. Voir [le format des cartes](ARCHITECTURE.md).
3. Dans [divine_catalog.json](../data/divine_catalog.json), ajouter une entrée à
   `families` sous la même clé. Pour une famille qui réutilise les boucliers,
   l’entrée peut avoir cette forme.

```json
{
  "morvhal": {
    "soul_icon": "res://assets/ui/souls/morvhal.svg",
    "powers": ["shield"]
  }
}
```

4. Importer les images et vérifier le laboratoire, le combat libre, les règles
   et le sélecteur après déblocage. Le combat libre montre tous les dieux,
   la collection équipe les dieux achetés et le laboratoire expose leurs
   familles. Vérifier aussi les conditions d’acquisition, les prix et les
   possibilités de composition de deck. Un catalogue de cartes utilisable en
   sélection doit fournir assez de choix à chaque palier.

La liste `powers` ordonne les explications affichées. Les effets de combat
proviennent des cartes. Les textes communs sont dans
[PowerGlossary.gd](../scripts/data/PowerGlossary.gd). Un pouvoir inédit
demande aussi une règle, des tests, son symbole, les éventuelles animations
et la prise en charge par l’IA.

## Choisir les modes et les objectifs

| Groupe | Effet |
| --- | --- |
| `all` | Ensemble calculé depuis les dieux déclarés, sans les neutres. |
| `original` | Six dieux du marathon, gains correspondants et quêtes historiques. Le deck de Stone réserve deux emplacements aux neutres. |
| `campaign` | Dieux admis en campagne et candidats pour la génération. Inclut les dieux d’origine. |
| `pantheon` | Adversaires et dieux éligibles aux médailles. Le deck « Sans dieu » peut toujours gagner sans médaille. |

Les trois listes explicites sont ordonnées. Un dieu ajouté au catalogue peut
donc rester hors campagne et hors Panthéon. L’ajouter à `campaign` ne crée
aucun niveau ni dialogue et ne change pas le marathon. Contrôler les tirages,
les drafts et l’équilibrage avant publication.

Le Panthéon exige un modèle `data/bosses/<id>.sspolicy` exécutable et un
encodage compatible dans [RLObservationEncoder.gd](../scripts/ai/neural/RLObservationEncoder.gd).
Ne pas déduire l’ordre des entrées neuronales de l’ordre des menus.
Changer le groupe modifie l’objectif de médailles (nombre de participants au
carré). Les résultats hors du groupe actif restent dans le profil tant que le
dieu existe dans le catalogue. Le jeu filtre leur affichage.

Pour les quêtes uniques [gods_unlocked et family_sets](../data/quests/quests.json),
`god_group` choisit le groupe, par défaut `all`. Un seuil numérique reste fixe.
`group_size` compte les dieux du groupe pour `gods_unlocked`.
`family_size` compte les lignées de chaque famille pour `family_sets`.
`souls_per_god` répartit le même montant entre les bénéficiaires, à raison
du montant indiqué **pour chacun**. Utiliser `souls_by_family` à la place pour
des montants distincts. Les quêtes livrées conservent leurs identifiants,
leurs reçus et leurs gains. Mettre à jour le texte d’une quête si son périmètre change.

## Réutiliser la logique dans une autre vue

Les modèles de [présentation](../scripts/ui/presentation/) peuvent être utilisés sans
instancier les menus mobiles. Les vues restent responsables des nœuds, du focus,
du défilement, des animations, des fenêtres et des ancres de tutoriel.

| Module | Responsabilité commune |
| --- | --- |
| `HomePresenter` | Identité, résumé du deck et accès aux modes, y compris le premier tutoriel. |
| `GodChoices` | Dieux débloqués, options du combat libre et sélection aléatoire. |
| `CollectionCatalog` | Aperçu des niveaux, secret, ordre et lignées équipées. |
| `DeckEditor` | Sélection, équipement, remplacement, enregistrement et copie protégée par la révision du profil. |
| `LaboratoryCatalog` | Filtres, lignées cachées et ordre des cartes au niveau maximal. |
| `ProfileSummary` et `QuestSections` | Progression, collection et répartition des quêtes. |
| `BattlePresenter` | Pose, tutoriel, tour local, scores et axe de visée. |

Les contrôleurs demandent une destination [ScreenId](../scripts/ui/navigation/ScreenId.gd).
[GameRoutes](../scripts/ui/GameRoutes.gd) résout la scène avant le cache et
l’ouverture. Sa table `MOBILE` reste la seule active. Les chemins canoniques
restent les clés des scénarios. La future vue doit enregistrer les mêmes
ancres, par exemple `collection.deck_panel`, sur ses propres contrôles.

Les couleurs et raretés sont dans [InterfacePalette](../scripts/ui/shared/InterfacePalette.gd).
Les dimensions de référence sont dans [MobileMetrics](../scripts/ui/mobile/MobileMetrics.gd).
[UITheme](../scripts/ui/UITheme.gd) conserve l’accès aux constantes et aux
styles actuels. Les dimensions locales propres à une scène restent dans sa vue.

## Vérifier une extension

Depuis la racine du dépôt, avec Godot 4.7.2 disponible sous le nom `godot`.

```powershell
python game/tools/check_quality.py --godot godot --import --export
python -m unittest discover -s game/tools/tests
```

[ModularityChecks](../tests/domain/ModularityChecks.gd) ajoute temporairement
un dieu et une carte en mémoire. La suite vérifie les choix, les filtres, les
objectifs, le marathon et la relecture d’un profil antérieur. Aucune entrée
fictive n’est publiée. Les soldes des familles ajoutées commencent à zéro
et les banques de deck sont vides. Un solde manquant pour une famille
historique ou déjà enregistrée reste une erreur.

Les fichiers de jeu et le catalogue déterminent les empreintes LAN.
Les métadonnées de présentation sont séparées de `gods.json`. Les sources
de données et de domaine entrent aussi dans l’empreinte des outils d’entraînement
RL. Recalculer les références d’entraînement lors d’une nouvelle campagne
d’apprentissage. Les six modèles livrés conservent leur format.
