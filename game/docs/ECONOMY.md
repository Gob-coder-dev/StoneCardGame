# Âmes, laboratoire et récompenses

Beastpact possède sept soldes d’âmes. La campagne paie des âmes neutres et des
âmes du dieu affronté. Les menus affichent les gains d’un combat ou d’une quête.
Les soldes se consultent au laboratoire.

## Laboratoire

La section Neutres et la puissance 2 sont disponibles au départ. Chaque section
divine s’achète avec les âmes de sa famille et rend le dieu jouable. La création
donne la forme N1. L’évolution achète la forme suivante avec des âmes de la
famille, selon le palier effectif de la forme demandée. Les formes acquises
restent sélectionnables dans les decks.

La Porte des Fontes installe le Creuset des Fontes et ouvre la puissance 3
ainsi que les épiques. La Cloche de Sève installe le Condenseur de Sève et
ouvre la puissance 4 ainsi que les légendaires. Les deux pièces améliorent
toutes les sections. Les règles sont dans \`data/economy/economy_config.json\`
et \`data/progression/content_gates.json\`.

## Campagne et quêtes

Les profils de récompense augmentent au fil de la campagne, avec une prime
de difficulté et de boss. Le générateur applique un coefficient de 0,8 aux
âmes neutres et de 2 aux âmes divines après conversion des lots du Pr. Stone
en âmes neutres. Les revanches rapportent le quart du barème de base, arrondi
à l’entier le plus proche par type d’âme. Une série verse ses gains à la
victoire finale. Le marathon donne 150 âmes neutres et 100 par dieu à la
première victoire, puis 14 neutres et 8 par dieu en revanche.
Le premier tutoriel donne les quatre cartes neutres nécessaires au départ
et complète le deck actif. Le fichier d’édition des gains est
\`data/campaign/authoring/reward_profiles.json\`. Le script
\`tools/build_campaign_v2.py\` régénère les données de campagne.

Une lignée nommée dans une récompense de quête unique se découvre via la
quête, puis évolue au labo. Pour une famille fermée, le coffre réserve une
attribution par lignée et la libère à l’ouverture de la section.

Le journal présente 22 quêtes classiques, dont 10 attribuent chacune une carte.
Les modes partagent un objectif avec trois indicateurs. Chaque famille du
bestiaire divin a un reçu distinct et verse 80 âmes à sa complétion.
Les objectifs à paliers progressent depuis le début du profil, sauf « La
couronne des oubliettes » qui demande dix découvertes après le palier légendaire.
Les quêtes terminées se consultent dans la section repliable du journal.

### Budget de la collection

Le calcul inclut les six sections, 77 créations et 179 évolutions. Les cinq
lignées de départ, les quatre du tutoriel et les dix de quête sont gratuites
à leur premier niveau. Les 18 niveaux à dieu variable peuvent ajouter jusqu’à
1 740 âmes au total. Le tableau les exclut des gains divins et ignore les
quotidiennes et les revanches. Il inclut les 40 âmes neutres de la quête PvP.

| Famille | Campagne fixe | Quêtes uniques | Dépenses | Solde |
|---|---:|---:|---:|---:|
| Neutres | 4 172 | 900 | 4 618 | 454 |
| Véskar | 1 528 | 930 | 2 254 | 204 |
| Nérava | 1 724 | 780 | 2 289 | 215 |
| Kharûn | 1 816 | 680 | 2 289 | 207 |
| Ilyr | 1 748 | 730 | 2 289 | 189 |
| Sylkha | 1 546 | 930 | 2 289 | 187 |
| Énigma | 1 770 | 730 | 2 289 | 211 |
| Total | 14 304 | 5 680 | 18 317 | 1 667 |

Le test `QuestChecks._test_solo_budget` simule une victoire par niveau et
les objectifs de combat solo, puis alterne les achats réels et les récoltes.
Il vérifie les dix cartes exclusives et le solde de chaque famille au niveau
maximal. Sans PvP, la marge totale est de 1 627 âmes.

Après l’enregistrement d’une récolte, le journal révèle chaque carte du
palier avec les couleurs de sa rareté. Une carte déjà possédée conserve son
niveau et apparaît sous le titre « Carte de quête ». Une carte réservée
affiche « Placé dans le coffre » à la fin de la révélation. Une seconde
demande pour le même palier ou l’ouverture de la section ne rejoue pas
l’animation. Les gains d’âmes seuls et les récompenses directes de campagne
ne déclenchent pas cette présentation.

### Récompenses secrètes du Panthéon

La première quête apparaît après six adversaires vaincus, y compris Sans dieu.
La récolte donne Chamallow N1, neutre sans lame de coût 0. Les 36 médaillons
et la première récolte rendent ensuite disponible Chamallow costaud N2,
de coût 20 avec quatre lames par face. Les formes partagent une seule
place par deck. Le laboratoire ne propose aucune des deux.

Le journal calcule les deux seuils à partir du Panthéon. L’inventaire,
le reçu et la quête sont enregistrés ensemble avant la révélation.
La rareté secrète est rouge. Les images pourront être renseignées dans
le champ asset de chaque forme de la lignée chamallow.

À la pose, avant l’attaque, Anti-pouvoir neutralise uniquement les monstres
adverses déjà présents en haut, en bas, à gauche ou à droite de Chamallow costaud.
La neutralisation dure jusqu’à la fin de la manche, même après une capture.
Les alliés conservent leurs pouvoirs et leurs liaisons d’Essaim. Seuls les
Miasmes émis par les sources neutralisées disparaissent, même à distance.
Les monstres posés ensuite peuvent déclencher leurs pouvoirs normalement.

## Sauvegarde et profil de test

Le profil version 16 stocke les soldes, les dieux ouverts, le plus haut
niveau acquis de chaque lignée, le coffre et les reçus de transaction.
Les médailles du Panthéon restent distinctes des gains économiques.
Un achat du laboratoire enregistre également l’événement de quête dans
la même écriture atomique. Le reçu de combat permet de reprendre une
finalisation interrompue sans verser à nouveau les gains.

Les anciens profils conservent leurs soldes et leurs cartes. La migration
complète les gains fixes sur preuve de paiement et reporte les récompenses
déjà reçues sur les nouveaux paliers. Les anciens tirages variables ne sont
pas recalculés, car leur reçu ne précise pas le dieu affronté.

La scène de développement \`res://tools/SeedLaboratoryProfile.tscn\`, lancée
avec l’exécutable de Godot Editor dans un répertoire utilisateur neuf, crée
un profil doté de 100 000 âmes par famille et des cinq cartes neutres du
tutoriel. Son marqueur local ouvre la carte de campagne et tous les paliers
dans l’éditeur. Le tutoriel reste régi par son état dans la sauvegarde de
campagne. Les exports utilisent la progression normale.
