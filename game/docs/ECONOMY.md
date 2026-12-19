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
