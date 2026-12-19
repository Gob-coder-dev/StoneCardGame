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
de difficulté et de boss. Les revanches rapportent le quart, arrondi à
l’entier le plus proche par type d’âme. Une série verse ses gains à la
victoire finale. Le marathon verse des âmes des six dieux et des âmes neutres.
Le premier tutoriel donne les quatre cartes neutres nécessaires au départ
et complète le deck actif. Le fichier d’édition des gains est
\`data/campaign/authoring/reward_profiles.json\`. Le script
\`tools/build_campaign_v2.py\` régénère les données de campagne.

Une lignée nommée dans une récompense de quête unique se découvre via la
quête, puis évolue au labo. Pour une famille fermée, le coffre réserve une
attribution par lignée et la libère à l’ouverture de la section.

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

À la pose, avant l’attaque, Anti-pouvoir neutralise les voisins orthogonaux
présents pour le reste de la manche. Il retire leurs symboles spéciaux et
recalcule l’Essaim et les Miasmes. Les alliés voisins perdent le poison en
cours. Les sources neutralisées perdent toutes leurs cibles. Les poses
ultérieures restent libres de déclencher de nouveaux effets.

## Sauvegarde et profil de test

Le profil version 15 stocke les soldes, les dieux ouverts, le plus haut
niveau acquis de chaque lignée, le coffre et les reçus de transaction.
Les médailles du Panthéon restent distinctes des gains économiques.
Un achat du laboratoire enregistre également l’événement de quête dans
la même écriture atomique. Le reçu de combat permet de reprendre une
finalisation interrompue sans verser à nouveau les gains.

La scène de développement \`res://tools/SeedLaboratoryProfile.tscn\`, lancée
avec l’exécutable de Godot Editor dans un répertoire utilisateur neuf, crée
un profil doté de 100 000 âmes par famille et des cinq cartes neutres du
tutoriel. Son marqueur local ouvre la carte de campagne et tous les paliers
dans l’éditeur. Le tutoriel reste régi par son état dans la sauvegarde de
campagne. Les exports utilisent la progression normale.
