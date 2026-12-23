# Beastpact — jeu Godot

Ce dossier est le projet Godot autonome du monorepo Beastpact. Les commandes de
ce document sont à exécuter depuis `game/`, sauf lorsqu'elles utilisent
explicitement `--path game`. Voir aussi le [README racine](../README.md).

Jeu de cartes stratégique mobile créé avec Godot. Deux joueurs s'affrontent sur
un plateau de 4 × 4 cases en posant des monstres-monstres : les lames de chaque
face capturent les cartes adverses, tandis que le dieu choisi donne accès à une
famille de pouvoirs et à son propre style de jeu.

L'univers actuel est un bestiaire d'horreur : monstres organiques, machines
vivantes, créatures coloniales et entités du hasard. Le projet cible Android,
mais se lance également sur ordinateur avec Godot.

| Moteur | Version du projet | Cible principale |
| --- | --- | --- |
| Godot 4.7.2 | 0.12.4 | Android, portrait 9:16 |

## Aperçu du jeu

- Plateau de **4 × 4** cases, avec 0 à 2 cases aléatoirement condamnées.
- Un deck contient **8 monstres**, pour un budget maximal de **80 points**.
- Chaque face ne peut contenir que **4 symboles** au total : lames, lames
  spéciales et boucliers utilisent les mêmes emplacements.
- Une capture réussit seulement si l'attaque est strictement supérieure à la
  défense de la face adverse. Une égalité ne capture pas.
- Le premier joueur est tiré au sort ; le gagnant contrôle le plus de monstres
  lorsque toutes les cases jouables sont remplies.

Un monstre se pose par toucher successif (carte, puis case) ou par glisser-déposer.
Les gestes tactiles sont prévus pour laisser défiler les écrans lorsqu'ils ne
deviennent pas un appui volontaire.

À la création du profil, **CAMPAGNE** ouvre la carte unifiée de 165 niveaux
contre l'IA et **PVP** ouvre un salon local. Deux téléphones
Android sur le même Wi-Fi peuvent créer et rejoindre une partie sans serveur
Internet, sans compte et sans service externe. Les deux modes partagent le même
plateau, le même moteur et les mêmes vues ; seul le driver du match change. Un
deck incomplet laisse le joueur sur l'accueil et ouvre une fenêtre modale
« DECK INCOMPLET ». Elle bloque les actions en arrière-plan, indique le nombre
de cartes manquantes et propose soit de fermer l'avertissement, soit d'ouvrir
directement la collection pour compléter le deck.

Après la victoire au marathon du Pr. Stone, le **PANTHÉON** et le
**COMBAT LIBRE** apparaissent ensemble au-dessus de Campagne et PVP.
Le Combat libre reste accessible avec un deck actif incomplet. Choisissez
un dieu et une composition pour chaque camp. Les trois onglets affichent les
huit emplacements du deck, y compris les cases vides. Confirmez pour appliquer
votre choix ou revenez en arrière pour l'annuler. « Copier mon dieu et mon
deck » crée une copie modifiable. En mode Miroir, les deux camps jouent
toujours la même composition.
Les choix de l’écran principal sont enregistrés immédiatement dans
`user://free_combat.cfg`. Les paramètres avancés et les decks temporaires
sont enregistrés à la confirmation, même si vous quittez sans combattre.
Un deck du profil reste lié à son emplacement et suit les modifications
faites au bestiaire.

Dans l'éditeur, le deck reste visible au-dessus du catalogue. Touchez une
lignée pour choisir une forme, ou un monstre du deck pour le remplacer, le
retirer ou changer sa forme. Le catalogue réunit par défaut les monstres du
dieu et les neutres. Filtrez par famille ou triez par coût, rareté ou nom.
Les deux camps utilisent uniquement les formes que vous possédez, y compris
en Sélection. Seuls les decks tirés au sort, dans le mode Aléatoire ou via
« Deck aléatoire », peuvent inclure des formes non acquises. Les tirages
respectent les paliers et raretés du laboratoire. Pour inclure un monstre secret
déjà obtenu, activez cette option dans les paramètres avancés.
Le plateau reste en 4 × 4 avec huit monstres par camp. On peut fixer le premier joueur,
montrer la main adverse et condamner jusqu'à deux cases à la main.

Les six difficultés utilisent l'IA de campagne, avec anticipation au dernier
cran. Les manches et les victoires sont comptées dans la série en cours
uniquement. Le Combat libre ne rapporte rien et ne modifie ni les statistiques
du profil, ni les quêtes, ni la campagne, ni le Panthéon.

Le salon PVP propose quatre préparations — **Classique** (dieu et deck du
profil), **Aléatoire** (dieux et decks générés à chaque manche), **Miroir** (un
loadout dupliqué pour les deux camps) et **Sélection** (draft parallèle de 60 s
avec deux offres par camp, huit choix indépendants et un deck local actualisé)
— et trois formats de série : **FT1**, **FT2** (premier à 2 victoires) et
**FT3** (premier à 3). Une égalité ne marque aucun point et rejoue une manche.
L'hôte choisit le mode, la série et le palier de puissance ; toute modification
remet les deux joueurs à PAS PRÊT, et les règles se verrouillent après le double
PRÊT. Les cartes sont limitées par `power_tier = niveau de forme + décalage de
rareté`, avec une exception explicite possible dans le catalogue.

Le Classique FT1 démarre immédiatement après le double PRÊT. Le Classique
FT2/FT3 initialise la série puis lance la manche depuis le salon, avec les
mêmes identifiants sur les deux appareils. Aléatoire, Miroir et Sélection
ouvrent l'écran dédié **Préparation PVP** : le loadout local y est présenté avec
le dieu et ses huit cartes illustrées. En Sélection, deux offres adverses
compactes restent visibles en haut, deux offres locales sont centrées et le
deck local `VOTRE DECK — X / 8` se met à jour après chaque choix ; aucun choix
ni deck adverse n'est exposé. L'écran de résultat propose ensuite une action
principale adaptée au format (REVANCHE, PARTIE SUIVANTE ou NOUVELLE SÉRIE),
**RETOUR AU SALON** qui ramène chaque joueur individuellement en conservant la
connexion ENet (l'autre voit `EN PARTIE`), et **QUITTER** qui ferme la session
et revient au choix Créer/Rejoindre.

Les profils du salon et les loadouts de manche sont stockés séparément. Les
dieux et decks générés restent temporaires : ils peuvent survivre aux manches
qui doivent les conserver dans une même série, mais sont détruits au retour au
salon. Une partie Classique suivante reprend toujours le dieu et le deck
enregistrés de chaque joueur, sans modifier `PlayerData`.

La préparation des modes n'est plus liée au réseau. `GameModeRules`,
`SeriesRules`, `GameLoadout`, `LoadoutGenerator`, `DraftEngine` et
`ModePreparationService` forment le socle commun ; `CampaignModeSession`
orchestre localement le même Classique, Aléatoire, Miroir ou Sélection contre
l'IA, y compris FT1/FT2/FT3. `CampaignContext.enter_node()` prépare la rencontre
et les drivers de combat lisent les loadouts temporaires installés dans
`BattleContext`. Les règles d'une rencontre ne sont plus choisies dans un écran
public séparé : chaque nœud de la carte porte son mode, son dieu, son deck, son
palier, son IA et son format. Voir [la campagne unifiée](docs/CAMPAIGN.md).

## Dieux et familles

Le joueur choisit un dieu. Son deck peut inclure les 24 lignées neutres et les
12 lignées exclusives de sa famille.

| Dieu | Famille | Identité de jeu |
| --- | --- | --- |
| Véskar, le Manipulateur | Les Aléators | Les lames roses se répartissent au hasard à la pose. Un pile ou face peut échanger deux faces opposées. |
| Nérava, la Mère des Fièvres | Les Flétris | Le Miasme affaiblit les ennemis présents à la pose, au voisinage, sur la rangée ou sur la colonne selon le monstre. |
| Kharûn, la Muraille | Les Remparts | Demi-boucliers qui augmentent la défense sans augmenter l'attaque. |
| Ilyr, le Guetteur Éternel | Les Veilleurs | Lames bleues qui attaquent à distance et traversent les alliés. |
| Sylkha, la Mère-Ruche | L'Essaim | Liaisons organiques entre alliés et bonus de lames d'aura partagés. |
| Énigma, la Machine Première | Les Assimilateurs | Le Pillage copie la défense de la face capturée en boucliers sur les autres faces de l'attaquant, selon la place disponible. À égalité au contact, le gain est divisé par deux et arrondi au supérieur. |

Le Miasme et l'Essaim nécessitent que le dieu du camp corresponde à la
famille du monstre source. Le Miasme ne touche pas les arrivants ultérieurs.

Pour le calcul interne du coût d'un deck, [MonsterCostRules](scripts/domain/MonsterCostRules.gd)
compte 0,75 point par lame rose et ajoute une seule fois le supplément de
pouvoir de famille de 1 point au monstre qui en porte. La pièce seule
n'entraîne aucun supplément.

## Cartes, raretés et évolutions

Le catalogue public contient **96 lignées** et **275 formes** jouables.

| Rareté | Lignées | Formes | Niveaux maximum |
| --- | ---: | ---: | ---: |
| Commune | 33 | 132 | 4 |
| Rare | 32 | 96 | 3 |
| Épique | 16 | 32 | 2 |
| Légendaire | 15 | 15 | 1 |

Chaque lignée ne peut figurer qu'une fois dans un même deck, quel que soit le
niveau sélectionné. Le filtre de collection permet d'apercevoir un niveau donné,
et la fiche **Infos** permet de consulter les formes puis d'équiper précisément
celle choisie.

Les illustrations sont stockées dans `assets/cards/`. Le catalogue public compte
**275 PNG**. Les 96 N1, les 81 N2, les 65 N3 et les 33 N4 sont
illustrés. Les Avortons des caves ont leurs quatre illustrations propres, avec
3, 6, 9 puis 12 individus. Toutes les lignées évolutives disposent désormais
d'une image propre pour chacun de leurs niveaux.
Les définitions de jeu
restent dans `data/monsters/` : modifier une image ne modifie donc ni les
statistiques ni les sauvegardes.

Au lancement, `CardArtCache` préchauffe en arrière-plan les illustrations du
dieu, du niveau et du deck actifs ; l'accueil affiche sa progression. La page
Cartes réutilise ensuite sa grille : un tri déplace les cartes existantes et un
changement de dieu conserve les 24 cartes neutres. Les six portraits de dieux
restent préparés pour la session, mais le jeu ne conserve jamais volontairement
les 275 illustrations de cartes dans son cache applicatif.

## Menus et lecture visuelle

La navigation inférieure donne accès à **Labo**, **Decks**, **Accueil**,
**Quêtes** et **Règles**. Le Labo affiche les soldes d’âmes et permet
d’ouvrir les sections divines, de créer des cartes et de les faire évoluer.
Les gains de campagne et de quêtes sont présentés dans leurs propres écrans.
La page Decks comporte :

- les six dieux, représentés par leurs portraits ;
- trois decks sauvegardés automatiquement pour chaque dieu ;
- le vidage d'un deck confirmé par une modale, qui libère ses huit emplacements
  sans modifier les deux autres ;
- la collection, le tri, le remplacement d'une carte et les fiches détaillées ;
- le choix du niveau à équiper, sans bouton de sauvegarde séparé.

La campagne se lit sur une **carte verticale unifiée** : cinq tutoriels Pr.Stone
ouvrent la progression, puis six initiations miroir (quatre communes du dieu et
quatre communes neutres, toutes N1) avant les branches qui mêlent plusieurs decks et les quatre modes,
les paliers et profils d'IA se mélangent sur des branches non exclusives. Un
nœud accessible reste jouable, un regroupement s'ouvre dès qu'un seul de ses
prédécesseurs est terminé, et les mini-boss facultatifs occupent des impasses.
Toucher un nœud ouvre sa fiche (adversaire, mode, palier, IA, deck, format) ;
le lancement mène à la préparation si le mode l'exige, puis au pile ou face et
au combat. Le résultat revient sur la carte, centrée sur le dernier nœud, et ne
valide le nœud qu'après la sauvegarde. Le profil affiche la progression réelle
de la carte, la collection, les résultats par dieu joué et par mode, ainsi que
les records de captures. Un filtre sépare campagne et PVP local. Voir
[la documentation de campagne](docs/CAMPAIGN.md).

L'interface adopte un thème d'arène machiavélique : fonds charbon, accents de
métal incandescent et halos néon violets ou carmin. Les formes restent discrètes
pour préserver la lisibilité des cartes et des règles. Les informations de
combat sont séparées visuellement afin de rester lisibles sur téléphone :

Le salon PVP garde la même arche de pierre et deux épées néon croisées à chaque
étape. Les écrans de résultat de campagne et de PVP partagent trois illustrations
selon le verdict : feux d'artifice aux nuances du dieu gagnant, crâne de cette
couleur en cas de défaite, ou deux épées aux couleurs des dieux en cas d'égalité.
Le détail de la direction artistique est dans
[IDENTITE_VISUELLE_MENUS.md](docs/IDENTITE_VISUELLE_MENUS.md).

| Élément | Information portée |
| --- | --- |
| Cadre minéral sombre de la carte | Famille du dieu |
| Contour extérieur simple | Rareté |
| Logo en haut à droite | Pouvoir de la carte |
| Case du plateau | Propriétaire : bleu pour le joueur, rouge pour l'adversaire |
| Grande croix ivoire | Case condamnée, non jouable |

Lors d'une capture, la case change de camp au moment de l'impact. La carte garde
donc toujours son cadre de rareté et de famille, même après plusieurs captures.

## Architecture

Le projet sépare volontairement les règles, la présentation et les données :

```text
data/                    Catalogue des cartes, dieux et adversaires
scripts/
  data/                  Chargement du catalogue, profil et migration des sauvegardes
  domain/                Règles pures : modes, séries, decks, coûts et pouvoirs
  application/           Orchestration des parcours sans dépendre des scènes
    campaign/             Façade, contexte, rencontres et migration de campagne
    economy/              Transactions, création et amélioration des cartes
    pvp/                 Contexte, salon et adaptation des loadouts réseau
  engine/                GameState, tours, résolution des combats et effets
  network/               Transport et protocole ; projections PVP dans network/pvp
  ai/                    Évaluation des coups, ripostes et recherche de fin de partie
  ui/                    Menus, cartes, plateau, HUD et composants tactiles
    campaign/            Carte de campagne, fiche de niveau et préparation locale
    collection/          Sélection de dieu/deck, collection et panneaux de cartes
    laboratory/          Sections, création et évolution des cartes
    combat/              Présentations, géométrie et animations de combat
scenes/                  Scènes Godot des menus, du combat et des composants
  campaign/              Carte, nœud, fiche et préparation de campagne
assets/                  Illustrations, portraits, icônes et thème
tests/                   Suites de règles, IA, interface et interactions tactiles
```

Le flux principal est le suivant :

1. `CombatResolver` calcule le placement, les attaques, captures et effets.
2. `TurnManager` organise les phases du tour et attend les présentations.
3. `BoardController` relaie les événements vers la vue.
4. `BoardView` et `BoardAnimationController` affichent le résultat sans modifier
   les règles ni relancer le hasard.

L'IA utilise le même moteur sur des copies de l'état : elle ne lit ni la main
réelle du joueur ni le prochain tirage aléatoire.

Les règles de deck reçoivent leur catalogue explicitement. La sauvegarde des
résultats de campagne reçoit le profil et l’opération d’enregistrement des
quêtes. Les contextes du jeu fournissent ces dépendances à l’exécution.

La campagne principale est un graphe orienté acyclique décrit par
`data/campaign/campaign_v2.json` : 165 nœuds, 193 arêtes et 13 sections
visuelles. Chaque nœud porte son adversaire, son mode, ses politiques de dieu et
de deck, son palier maximal, son profil d'IA et son format de série. Les
positions ne servent qu'au rendu ; elles ne débloquent aucune branche. Terminer
un nœud ouvre toutes ses sorties, un regroupement utilise la règle ANY, et une
impasse doit être déclarée. Les mini-boss facultatifs sont sans sortie ; un
mini-boss obligatoire ne peut pas être contourné. `CampaignValidator` et
`CampaignAudit` contrôlent ces invariants et les métriques de contenu avant
l'ouverture de la carte.

Les six dieux et Pr.Stone, un adversaire sans dieu qui utilise exclusivement des
cartes neutres, restent la source de contenu. Les anciens parcours par dieu,
leurs écrans et leurs fabriques ont été retirés du jeu. Seule la conversion
des sauvegardes historiques est conservée. Les paliers tiennent compte de la rareté sans modifier le niveau
réel des formes : les épiques commencent au palier 3 et les légendaires au
palier 4. Le deck ne dépend que du nœud et du palier ; l'IA règle séparément sa
précision continue de 0 à 100 % (57 valeurs distinctes dans la campagne, dont
142 profils non multiples de 25) et son anticipation.

Pour le détail de la campagne, du format JSON et de la migration, voir
[CAMPAIGN.md](docs/CAMPAIGN.md). Pour le détail des responsabilités, des signaux
et des fichiers, voir [l'architecture complète](docs/ARCHITECTURE.md). Pour la
palette et les choix de mise en page, voir
[l'identité visuelle des menus](docs/IDENTITE_VISUELLE_MENUS.md).
Les âmes, le laboratoire, les quêtes et les récompenses sont décrits dans
[ECONOMY.md](docs/ECONOMY.md).
Le PVP local (rôles, ports, protocole, autorité de l'hôte, limites et dépannage)
est décrit dans [PVP_LOCAL.md](docs/PVP_LOCAL.md).
La banque de sons, ses déclencheurs et son arborescence sont décrits dans
[data/audio/README.md](data/audio/README.md).
L’univers, les familles et les dieux sont décrits dans la
[direction artistique](docs/DIRECTION_ARTISTIQUE_MONSTRES.md).
L’[index de la documentation](docs/README.md) regroupe les références du projet,
dont le bestiaire et la direction artistique.

## Données et sauvegarde

Les données de contenu sont validées au démarrage :

- `data/monsters/manifest.json` et ses sept familles : lignées, formes, coûts,
  symboles et pouvoirs ;
- `data/gods.json` : dieux, familles, couleurs, descriptions et portraits ;
- `data/campaign/campaign_v2.json` : graphe de la campagne unifiée, 165 nœuds,
  193 arêtes et 13 sections, chargé et validé par `CampaignContentLoader`,
  `CampaignValidator` et `CampaignAudit` ;
- `data/economy/economy_config.json` : prix des sections, de la création et des
  évolutions, deck de départ et récompenses du premier tutoriel ;
- `data/progression/content_gates.json` : jalons de progression et accès aux
  paliers du laboratoire.

La bibliothèque `tools/campaign_deck_library.json` est une source de
construction hors exécution : elle fournit les 87 decks fixes uniques validés
dans la campagne.

Le profil local est enregistré dans `user://savegame.json`. Le format actuel est
la version 16. Il conserve le pseudo, les statistiques, les trois decks de chaque
dieu et de la banque neutre, le deck sélectionné, les soldes d’âmes, les sections
divines ouvertes, le plus haut niveau acquis par lignée, les récompenses
conservées au coffre, les quêtes, le palmarès du Panthéon et les curseurs des
transactions de campagne. Après sauvegarde des gains d’une manche, le profil
conserve son reçu jusqu’à l’enregistrement de la progression et des quêtes.
Le jeu reprend une écriture en attente au démarrage. Un profil d’une version
future est protégé contre l’écrasement. Les écritures passent par un fichier
temporaire pour éviter un profil partiellement écrit.

La progression de la campagne est séparée dans
`user://campaign_progress.json` : version de campagne, nœuds terminés, tentatives,
dernier nœud consulté, états de tutoriel et archive de migration. Elle ne
contient jamais les arêtes, les decks générés ni une route choisie. Les deux
fichiers utilisent le même remplacement atomique. Une progression d’une version
future est protégée contre l’écrasement. Les anciennes victoires par
dieu ne sont converties que lorsqu'elles désignent un seul nœud sans ambiguïté ;
les autres sont archivées. Les totaux historiques sont conservés et attribués
à la campagne ; les anciens compteurs par adversaire sont retirés du profil
après sauvegarde réussie de leur conversion. Les ventilations par dieu joué et
par mode, les records et les résultats PVP commencent à la mise à jour. Chaque
manche FT2/FT3 est comptée séparément ; abandonner la série casse la série de
victoires sans ajouter une manche fictive. Voir
[CAMPAIGN.md](docs/CAMPAIGN.md).

Les IDs de contenu sont descriptifs et stables : une carte utilise par exemple
`avortons_des_caves_n2`, et les dieux utilisent `veskar`, `nerava`, `kharun`,
`ilyr`, `sylkha` et `enigma`. Les sauvegardes ne contiennent que ces IDs actifs.

## Ouvrir le projet

1. Installer [Godot 4.7](https://godotengine.org/download/) ou une version plus
   récente compatible.
2. Dans Godot, choisir **Importer** puis sélectionner ce dossier.
3. Ouvrir le projet et lancer la scène principale `scenes/menus/MainMenu.tscn`.

Le projet utilise un canevas de référence de 1080 × 1920 avec étirement
`canvas_items` et l'aspect `expand` : les écrans plus hauts que le 9:16
reçoivent de l'espace supplémentaire au lieu de bandes noires. Les motifs
centrés gardent une échelle uniforme ; les salles BOARD et PVP ancrent en plus
leurs rails et arches à la largeur réelle pour rester plein cadre sur tablette.
Les compositions de combat et de préparation utilisent largeur et hauteur
disponibles : le Redmi de référence expose environ 1080 × 2400 au layout,
contre 1200 × 1920 pour la tablette.

## Tests

Les suites sont autonomes : aucune extension de test n'est nécessaire. Depuis la
racine du projet, avec Python 3.10+ et `godot` disponible dans le `PATH` :

```sh
python tools/check_quality.py --godot godot --import --export
python -m unittest discover -s tools/tests -v
```

Le lanceur isole `user://` pour chaque processus, contrôle la fermeture et
conserve ses journaux dans `../.tmp/quality/`. L'export ZIP vérifie les données
embarquées sans nécessiter de SDK Android ; il ne produit pas un APK installable.
Un débogueur local capture aussi les erreurs et avertissements de compilation
dès le lancement, puis vérifie tous les scripts de production et l'accueil.
La CI exécute ces mêmes contrôles. Les commandes Godot directes ci-dessous
restent disponibles pour le diagnostic ; elles utilisent le profil local du poste.

```sh
godot --headless --fixed-fps 60 --path . res://tests/GodSystemChecks.tscn
```

Cette suite couvre le catalogue, les sauvegardes, les règles de combat, les six
familles, l'IA, les animations, les menus, les régressions de rendu, la campagne
unifiée (graphe, validateur, progression, migration, rencontres et résultat) et
le PVP local (protocole, salon, modes et séries, génération des loadouts, draft,
confirmations et commandes validées par l'hôte).

```sh
godot --headless --fixed-fps 60 --path . res://tests/TouchInputChecks.tscn
```

Cette suite injecte de vrais événements tactiles et vérifie notamment le
défilement, les appuis, l'inertie, le multitouch, la fermeture des panneaux
modaux, la pose de cartes et la carte de campagne (nœud verrouillé, fiche,
rejeu et glissement sans activation). Le résumé imprimé par chaque lanceur est la source
de vérité : le nombre de vérifications évolue avec les fonctionnalités et n'est
volontairement pas figé ici. Une livraison est valide uniquement lorsque les
deux commandes terminent avec le code `0`, sans échec ni erreur Godot.

Les tests automatisés ne remplacent pas une vérification visuelle sur téléphone
après export : les animations, le confort des gestes et la lisibilité doivent
aussi être testés sur l'écran cible.

## Export Android

Les six modèles `.sspolicy` des défis sont suivis dans `data/bosses/`.
Ce jeu de modèles est celui du pilote. Le contrôle d’export
`tools/check_quality.py --export` vérifie que le paquet contient une copie exacte de chaque modèle
attendu par le catalogue des dieux.

1. Installer le JDK 17 et le SDK Android.
2. Dans Godot, ouvrir **Projet → Export → Android**.
3. Configurer un keystore de signature pour une distribution, ou utiliser le
   keystore de débogage pour les essais locaux.
4. Exporter l'APK depuis le préréglage Android.

Les fichiers de build, APK, clés et exports sont volontairement exclus de Git.
