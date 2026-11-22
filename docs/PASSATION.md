# Passation Traffic Simulation

## Projet

Traffic Simulation est un jeu personnel pour iPhone et iPad, inspiré de Mini Motorways (mêmes mécanismes de base : tracer des routes entre des maisons et des destinations de même couleur, demande qui s'accumule, défaite en cas de débordement), avec une **simulation de trafic réaliste** comme cœur du projet. Distribution par TestFlight uniquement, pas d'Apple TV. Nom, graphismes et sons propres au projet (pas ceux du jeu d'origine).

| Élément | Valeur |
|---|---|
| Dépôt | `soulielapro/traffic-simulation` (privé), branche `main` |
| Identifiant de bundle | `com.soulielapro.trafficsimulation` |
| Nom affiché | Traffic Sim (`APP_DISPLAY_NAME` dans `Config/Base.xcconfig`) |
| Version | `MARKETING_VERSION` dans `Config/Base.xcconfig` ; numéro de build = numéro Codemagic |
| Plateformes | iOS et iPadOS 26.0 minimum, Swift 6 |
| Build | Codemagic, workflows « TestFlight (iOS) » et « Tests (TrafficEngine) », lancés à la main |
| Variables Codemagic | groupe `app_store_3` (4 variables Secret, voir `docs/MISE-EN-ROUTE.md`) |
| Projet Xcode | généré par XcodeGen à partir de `project.yml`, jamais versionné |

## Plan par phases

1. **Moteur de trafic testé et banc d'essai** (0.1.0, livré) : grille, graphe routier, modèle de conduite IDM, carrefours, itinéraires adaptatifs, tests de réalisme ; appli de démonstration avec trois expériences.
2. **Carte du jeu et tracé des routes** (0.2.0, livré) : carte générée (lac, montagnes), tracé au doigt avec stock de tronçons, gomme, zoom et déplacement, réseau modifiable pendant la simulation, quelques maisons et destinations fixes.
3. **La partie** (0.3.0, livré) : maisons et destinations qui apparaissent au fil des jours, demandes (pins) servies par des allers-retours, compte à rebours et défaite, score et record.
4. **Progression** : 4a (0.4.0, livré) récompense hebdomadaire au choix, ponts, tunnels, autoroutes, pose de giratoires et de feux ; 4b (0.5.0, livré) sons, réglages, sauvegarde de la partie en cours.
5. **Refonte de la carte** (0.6.0) : carte 32 × 22 avec rivière et zone ouverte qui s'agrandit chaque semaine, destinations sur 2 × 2 cases, quartiers de maisons, 6 couleurs et destinations supplémentaires, routes plus larges aux virages arrondis, autoroutes surélevées droites ou courbes.
6. **Lisibilité et terrain** (0.7.0) : alerte de débordement, barre d'outils à icônes et horloge de la semaine, voitures garées, numéros d'autoroute, impasses en raquette ; quatre types de carte (rivière, côte, baie, lacs), collines et tunnels qui tournent, ponts longs, quartiers plus denses.
7. Ajouts : défi quotidien à graine fixe, bac à sable, éditeur de cartes, météo et travaux, statistiques, mode daltonien, retour haptique.

## Architecture

```
traffic-simulation/
├── App/                          # appli SwiftUI, deux onglets : Carte et Banc d'essai
│   ├── TrafficSimulationApp.swift
│   ├── GameModel.swift           # partie en cours : boucle, gestes, outils, caméra
│   ├── BenchModel.swift          # banc d'essai : boucle, choix de l'expérience
│   ├── NetworkGeometry.swift     # segments des voies en mètres (banc d'essai)
│   ├── RoadGeometry.swift        # formes des routes (virages arrondis, autoroutes courbes) et position des voitures
│   ├── MapDecor.swift            # décor de la carte (prairie, champs, lacs, montagnes, forêts, nuages)
│   ├── SoundPlayer.swift         # effets sonores (session audio « ambient »)
│   ├── Views/                    # GameView, GameCanvas, MapPieces, LegendView, TutorialView, SettingsView, BenchView, ControlsPanel, TrafficCanvas
│   └── Resources/                # Assets.xcassets (icône, couleur d'accent), Sounds/ (10 fichiers WAV)
├── Packages/TrafficEngine/       # moteur sans interface, testé par `swift test`
│   ├── Sources/TrafficEngine/
│   │   ├── Grid.swift            # GridPoint, Terrain, GridMap
│   │   ├── RoadNetwork.swift     # nœuds, voies (2 par route), contrôle des carrefours, erreurs
│   │   ├── DriverModel.swift     # IDM (DriverParameters)
│   │   ├── SimulationConfig.swift# pas de temps, carrefours (JunctionTiming), routage
│   │   ├── Router.swift          # coût jusqu'à destination (Dijkstra inversé sur les voies)
│   │   ├── Simulation.swift      # boucle de simulation
│   │   ├── SimulationTypes.swift # états publics, Demand, Trip, statistiques, instantané
│   │   ├── RandomGenerator.swift # SplitMix64 reproductible
│   │   └── Scenarios.swift       # anneau, carrefour, deux itinéraires, petite ville
│   ├── Sources/GameCore/         # règles du jeu, sans interface
│   │   ├── GameMap.swift         # terrain, maisons, destinations, génération par graine
│   │   ├── RoadPlanner.swift     # cases sous le doigt, plan de construction, gomme, plan d'autoroute
│   │   ├── Motorway.swift        # autoroute surélevée : courbe de Bézier entre deux cases
│   │   ├── MapCamera.swift       # zoom et centre, conversions écran-carte
│   │   ├── GameSession.swift     # partie : règles (GameRules), bâtiments, demandes, score, rejeu
│   │   └── GameRecord.swift      # partie sauvegardée : graine, règles, actions numérotées par pas
│   └── Tests/                    # 83 tests Swift Testing en 16 suites (moteur et jeu)
├── Config/                       # Base.xcconfig, PrivacyInfo.xcprivacy
├── scripts/                      # codemagic_prepare.sh, testflight.sh (repris de Bobine)
├── docs/                         # MISE-EN-ROUTE.md, PASSATION.md
├── codemagic.yaml
└── project.yml
```

## Modèle de trafic (choix et calibrage)

Les paramètres ont été calibrés sur un prototype exécutable (Python, même algorithme) avant l'écriture du Swift, faute de compilateur Swift dans l'environnement de Claude.

- **Grille** : une case = 50 m. Routes entre cases voisines, droites (50 m) ou diagonales (70,7 m). Deux diagonales ne peuvent pas se croiser sans carrefour. Rue 50 km/h, autoroute 90 km/h. Circulation à droite.
- **Conduite (IDM)** : temps inter-véhiculaire 1,2 s, accélération max 1,0 m/s², décélération confortable 1,5 m/s², distance à l'arrêt 2 m, longueur 4,5 m, freinage max 9 m/s². Intégration balistique à pas fixe (1/30 s dans l'appli, 0,1 s dans les tests lourds, résultats identiques). Ralentissement avant les virages (9 m/s à 45°, 6 m/s à 90°, 3 m/s en demi-tour, 7 m/s dans un giratoire) et avant la destination (4 m/s).
- **Carrefours** (3 routes ou plus) : un véhicule ne franchit qu'après avoir reçu la priorité, et seulement s'il y a de la place sur la route de sortie (pas de blocage du carrefour, donc remontée de file). Priorité : 2 s entre deux passages, toutes directions confondues. Giratoire : 1,2 s, demande dès 35 m, peu de ralentissement. Feux : deux phases (gauche-droite puis haut-bas), 15 s de vert, 3 s de rouge intégral, 2 s par véhicule et par voie ; feux non synchronisés (décalage d'un quart de cycle selon le nœud). Les véhicules qui convergent vers la même voie s'insèrent l'un derrière l'autre.
- **Itinéraires** : toutes les 2 s, coût jusqu'à chaque destination (Dijkstra inversé sur les voies) à partir de la vitesse mémorisée par voie (constante de temps 10 s), plus l'attente estimée aux carrefours et une pénalité de virage. À chaque carrefour, le conducteur choisit parmi les voies qui le rapprochent strictement de sa destination (aucune boucle possible), avec un choix logit (écart de 8 s) qui répartit le trafic au lieu de basculer tout le monde. Les conducteurs déjà engagés ne changent d'avis que si l'écart dépasse 16 s.
- **Départs** : un trajet attend à son origine tant qu'il n'y a pas de place (7,5 m) ; c'est la base des futurs pins de demande. Une destination inatteignable laisse le trajet en attente.
- **Reproductibilité** : générateur SplitMix64 et pas fixe, aucune itération sur un dictionnaire ou un ensemble qui influence le résultat ; même graine, même partie.

Résultats de calibrage (prototype, anneau de 2 km sans virages) : fluide jusqu'à environ 50 véhicules/km ; débit maximal d'environ 1 700 véhicules/h ; vague d'arrêts (« bouchon fantôme ») à 70 véhicules/km. Carrefour à 2 400 véhicules/h demandés : priorité environ 1 600/h avec remontée de file, feux environ 1 850/h, giratoire environ 2 200/h sans file.

## Règles du jeu (phase 2)

- **Carte** : 20 × 14 cases (1 000 × 700 m), générée à partir d'une graine (même graine, même carte) : un lac au rivage irrégulier, une petite chaîne de montagnes, 2 destinations (bleue, orange) sur terrain dégagé, 3 maisons par couleur. Les maisons et destinations sont fixes ; leur apparition progressive est prévue en phase 3.
- **Tracé** : le doigt passe de case en case (les cases sautées sont complétées, droites ou diagonales). Le tracé est prévisualisé (bleu) et construit au lever du doigt. Il s'arrête au premier tronçon impossible (pointillés rouges), avec la raison affichée : eau ou montagne, bâtiment déjà desservi (une seule route par maison ou destination, donc pas de traversée), croisement de diagonales, stock épuisé, hors carte. Les routes déjà construites sont gratuites.
- **Stock** : 40 tronçons au départ, un par tronçon droit ou diagonal, rendu par la gomme. Les récompenses hebdomadaires viendront en phase 4.
- **Gomme** : efface le tronçon le plus proche du doigt (à moins de 0,35 case). Les voitures qui étaient dessus rentrent chez elles et repartent plus tard ; celles qui devaient l'emprunter changent d'itinéraire (demi-tour autorisé aux impasses) ; celles qui ne peuvent plus atteindre leur destination rentrent aussi.
- **Demande** : chaque maison envoie un conducteur vers une destination de sa couleur (60 par heure en trafic normal, réglable : faible, normal, fort, très fort). Une maison garde au plus 3 départs en attente, affichés par des points rouges au-dessus d'elle (préfiguration des pins de demande).
- **Caméra** : pincer pour zoomer (×1 à ×4), outil Déplacer pour faire glisser la carte, double tap pour revenir à la vue entière. Un pincement pendant un tracé l'annule.
- **Rendu** : SwiftUI `Canvas` plutôt que SpriteKit, comme prévu au départ. Raisons : un seul code de dessin pour la carte et le banc d'essai, pas d'incertitude sur l'isolation des classes SpriteKit en Swift 6 (impossible à vérifier sans compilateur), et des performances suffisantes à cette échelle (quelques centaines de voitures). SpriteKit ou Metal restent possibles si l'iPhone peine.

## Règles de la partie (phase 3)

Réglages dans `GameRules` (valeurs par défaut ci-dessous).

- **Temps** : une journée dure 120 s simulées (2 min à ×1). Le titre affiche la semaine et le jour.
- **Départ** : carte sans bâtiment, puis une destination bleue et deux maisons bleues. Une nouvelle couleur (destination et deux maisons) arrive au début des jours 2, 4 et 7 (4 couleurs au maximum). Une maison supplémentaire apparaît environ toutes les 45 s, pour la couleur qui en a le moins, jamais sur une route ni dans l'eau. Depuis la 0.5.2, elle se place à 2 à 5 cases de sa destination, au plus près des routes qui y mènent (voir « Équilibrage (0.5.2) »).
- **Demandes** : chaque destination reçoit des demandes (pins) au rythme de 0,6 par minute et par maison de sa couleur reliée à elle (au moins 2 maisons comptées depuis la 0.5.2), +4 % par jour plafonné à +50 % depuis la 0.5.4 (+12 % sans plafond avant), la première 20 s après son apparition. Pour chaque demande, une voiture part de la maison la plus proche de la même couleur qui a encore une voiture chez elle (2 par maison) et une route jusqu'à la destination. Arrivée, elle marque 1 point, reste garée 4 s, puis rentre.
- **Défaite** : dès 8 demandes qui attendent une voiture (depuis la 0.5.4 ; avant, les voitures en route comptaient aussi), le compte à rebours de la destination démarre (anneau rouge). S'il atteint 60 s, la partie est perdue. Il repart de zéro si la destination redescend sous 8.
- **Stock** : 35 tronçons au départ, +6 chaque nouveau jour, +20 au début de chaque semaine (30 et +5 avant la 0.5.2).
- **Record** : meilleur score gardé dans `UserDefaults` (clé `bestScore`), d'où la déclaration UserDefaults (raison CA92.1) dans le privacy manifest.
- Le menu Trafic de la 0.2.0 a disparu : le trafic vient maintenant des demandes.

## Progression (phase 4a)

- **Inventaire** (`Inventory`) : giratoires, feux, ponts, tunnels, tronçons d'autoroute. Au départ : 1 giratoire et 1 pont (`GameRules.startingInventory`).
- **Récompense de la semaine** : au début de chaque semaine (jour 8, 15…), la partie se met en pause, donne 20 tronçons et propose 2 récompenses différentes tirées parmi : 1 giratoire, 2 feux, 2 ponts, 1 tunnel, 8 tronçons d'autoroute, 15 tronçons. La partie reprend après le choix.
- **Ponts et tunnels** : un tracé qui entre dans l'eau (ou une montagne) depuis la terre devient un pont (ou un tunnel) s'il en reste un en stock. Il doit aller tout droit, sur un seul type d'obstacle, 4 cases au plus, et ressortir sur la terre ; sinon il n'est pas construit. Il ne coûte aucun tronçon. Effacer un morceau efface tout l'ouvrage et le rend à l'inventaire. Le réseau du moteur ne vérifie plus le terrain dans une partie : c'est le planificateur qui le fait.
- **Autoroutes** : interrupteur « Autoroute » dans l'outil Construire quand il reste des tronçons d'autoroute ; les tronçons tracés sont à 90 km/h et utilisent ces tronçons-là. Effacer en rend un.
- **Équiper** : nouvel outil ; toucher un carrefour (3 routes ou plus) propose giratoire ou feux (selon le stock) ou le retour à la priorité, qui rend l'équipement. Un équipement reste sur la case si le carrefour perd des routes (il redevient actif s'il en regagne), sans être rendu.
- **Dessin** : autoroutes plus larges à bord orange, ponts à tablier brun, tunnels sombres en pointillés, giratoires avec îlot vert, feux en points verts et rouges.
- Gestes : double tap pour la vue entière, simple tap pour l'outil Équiper (le simple tap attend un court instant de vérifier qu'il n'y a pas de double tap).

## Rendu de la carte (0.4.1)

- **Principe** : le décor (`MapDecor`) est purement visuel, sans effet sur le jeu. Il est construit une fois par carte à partir de la graine, en mètres, sous forme de `Path`, puis dessiné à chaque image à travers la transformation de la caméra (`Path.applying`), ce qui reste léger. Les arbres sous les routes et les bâtiments sont retirés à chaque changement du réseau ou des bâtiments.
- **Décor** : prairie en dégradé avec taches d'herbe et petites touffes ; jusqu'à 4 champs (blé, culture verte, terre labourée) avec sillons et haie ; lacs faits de disques qui se chevauchent (rives arrondies), plage, eau en dégradé, deux courbes de profondeur calculées d'après la distance au rivage, écume et reflets scintillants ; montagnes à plusieurs sommets, face éclairée, face ombrée, neige ; forêts en massifs et arbres isolés (trois verts, ombre, reflet) ; ombres de nuages qui dérivent.
- **Objets** : routes avec ombre, trottoir, asphalte et marquage central (dès que les cases font plus de 22 points) ; autoroutes à bord jaune ; ponts à garde-corps ; tunnels avec portails ; giratoires avec îlot planté ; maisons avec jardin, haie, toit à deux pans et cheminée ; destinations avec parking marqué et toit coloré ; pins en forme de repère ; voitures avec ombre et pare-brise.
- **Mise en scène** : carte posée sur un fond sombre avec ombre portée (effet maquette), vignettage. Cycle jour/nuit sur chaque journée de jeu (crépuscule de 72 à 82 % de la journée, nuit jusqu'à 94 %, aube ensuite) avec assombrissement par multiplication, phares et halos des bâtiments par addition de lumière. Menu : « Ambiance (jour et nuit, nuages) » pour couper ces effets.
- Un aperçu approximatif a été rendu avec Python (PIL) pour régler les couleurs avant livraison ; le rendu réel est celui de SwiftUI.

## Sons, réglages et sauvegarde (0.5.0)

- **Sons** : 10 effets synthétisés pour le projet (script Python avec numpy, aucun son tiers) : construction, effacement, blocage, équipement, livraison, nouveau bâtiment, nouveau jour, récompense, alerte de débordement, fin de partie. WAV mono 44,1 kHz dans `App/Resources/Sounds`, copiés à la racine du bundle. `SoundPlayer` : session audio `.ambient` (se mélange à la musique des autres applis, respecte le mode silencieux), 3 lecteurs par son, intervalle minimal par son (livraison 0,25 s, alerte 2 s). Pas d'entrée Info.plist nécessaire.
- **Réglages** (`SettingsView`, clés `SettingsKeys` dans UserDefaults via `@AppStorage`) : sons et volume, retours haptiques, ambiance, affichage des bouchons, difficulté (Détendu, Normal, Difficile, appliquée à la nouvelle partie via `Difficulty.rules`), effacement du record, version.
- **Sauvegarde** : la simulation étant déterministe, `GameRecord` ne contient que la graine, les règles, les actions du joueur (construire un plan, effacer, équiper, choisir une récompense) et le nombre de pas. Fichier JSON `current-game.json` dans Application Support, écrit après chaque action, toutes les 300 étapes (10 s simulées) et quand l'appli passe en arrière-plan ; supprimé en fin de partie. Au lancement, la partie est rejouée en accéléré par tranches de 1 500 pas avec une barre de progression. Le rejeu redonne exactement le même état (test « Saved games »). Limite : une future version qui modifierait le moteur ou les règles ferait diverger le rejeu d'une sauvegarde ancienne (champ `format` prévu pour gérer ce cas).

## Aide : légende et tutoriel (0.5.1)

- **Pièces de carte partagées** : `App/Views/MapPieces.swift` contient le dessin des routes (ombres, trottoirs, asphalte, marquage, ponts, tunnels), des giratoires, des feux, des maisons, des destinations, des pins, de l'anneau rouge et d'une voiture. `GameCanvas` et la légende utilisent les mêmes fonctions : un changement de dessin s'applique partout.
- **Légende** (`LegendView`) : bouton « ? » en haut à gauche et entrée « Légende » du menu. Chaque élément est dessiné sur un coin de prairie (`MapPictureView`, `LegendPicture`, `PictureLayout` en cases), avec bâtiments, demandes, routes, carrefours, trafic, barre du bas et gestes.
- **Tutoriel** (`TutorialView`) : 5 pages (relier, pins, dessiner, bouchons, bouton « ? »). Ouvert automatiquement au premier lancement (clé `tutorialSeen` dans UserDefaults, `HelpKeys`), puis depuis la légende ou le menu.
- La partie se met en pause pendant la légende et le tutoriel, et reprend à la fermeture si elle tournait.

## Équilibrage (0.5.2)

Constat de Laurent sur iPad (0.5.0/0.5.1) : partie perdue vers les jours 4-5 faute de tronçons, avant même d'avoir des bouchons. Prototype Python (200 cartes, joueur idéal qui relie chaque maison en ligne droite au réseau de sa couleur, sans détour) :

| Fin du jour | Maisons | Tronçons nécessaires, ancien placement | Nouveau placement | Stock donné, avant | Stock donné, 0.5.2 |
|---|---|---|---|---|---|
| 1 | 4 | 14 | 7 | 30 | 35 |
| 2 | 9 | 31 | 15 | 35 | 41 |
| 4 | 16 | 52 | 27 | 45 | 53 |
| 8 | 25-28 | 75 | 48 | 65 (+20) | 77 (+20) |

- **Placement des maisons** (`GameMap.spotForHouse(near:joining:network:random:)`) : toutes les cases libres à 2-5 cases (distance de Tchebychev) de la destination sont notées : distance à la route la plus proche reliée à la destination (ou à la destination tant qu'elle n'a pas de route) + 0,25 × distance à la destination + hasard (0 à 1,2). La meilleure l'emporte ; à défaut, 2-9 cases, puis n'importe où. Les maisons d'une couleur forment ainsi un quartier autour de leur destination. `GameSession.roadCells(connectedTo:)` calcule les cases de route reliées (parcours en largeur, résultat trié pour la reproductibilité). `GridPoint.chebyshevDistance(to:)` ajouté au moteur.
- **Demande** : seules les maisons reliées à la destination comptent (`canReach`), avec un minimum de `minimumDemandHouses` = 2 (borné par le nombre de maisons de la couleur). Une maison impossible à relier ne rend donc plus la partie plus difficile, et relier une maison apporte plus de voitures (2) que de demande. La limite devient le trafic : entrée unique des destinations, carrefours saturés.
- **Stock** : 35 au départ et +6 par jour (Détendu 45, Difficile 30 et +5).
- **Sauvegarde** : `GameRecord.currentFormat` passe à 2. Une partie en cours sauvegardée par une version antérieure est ignorée (elle ne se rejouerait plus à l'identique).
- **Lacs** : les disques qui composent un lac sont fusionnés (`Path.normalized(eoFill: false)`, iOS 17+) ; le liseré blanc du rivage ne dessine plus un cercle autour de chaque disque.
- Semaine et jour ajoutés dans la barre du bas (le titre n'est pas visible sous la barre d'onglets de l'iPad).

## Demande et débordement (0.5.4)

Constat de Laurent : vers le milieu de la semaine 2, une destination déborde alors que tout est relié, sans bouchon, avec une dizaine de maisons par couleur. Simulation Python d'une destination sans aucun encombrement (maisons à 2-5 cases, trajet aller ≈ 14 s + distance à 8 m/s, 100 parties) :

| Règles | Parties perdues | Jour médian de la défaite |
|---|---|---|
| 0.5.3 : voitures en route comptées, +12 %/jour | 100/100 | 12 |
| Seulement les demandes en attente, +12 %/jour | 100/100 | 16 |
| 0.5.4 : seulement les demandes en attente, +4 %/jour plafonné à +50 % | 0/100 | jamais (sans bouchon) |

- Deux défauts : (1) une voiture en route gardait son pin dans le décompte, donc à forte demande les seules voitures en route dépassaient 8 ; (2) la demande par maison croissait sans limite (×2,3 au jour 12) alors qu'une maison n'a que 2 voitures : la défaite était arithmétique, quel que soit le réseau.
- `checkOverflow` ne compte plus que `unassigned`. `GameRules.maximumDemandGrowth` (1,5) plafonne la croissance ; `demandGrowthPerDay` passe à 0,04. Avec 0,6 × 1,5 = 0,9 demande par minute et par maison, deux voitures suffisent tant que le tour complet reste sous environ 130 s : on perd quand les voitures ne reviennent pas (bouchons, maisons trop loin, trop peu de maisons reliées).
- `DestinationStatus` : `waiting` et `onTheWay` (`pins` devient leur somme calculée). Dessin : pin plein pour une demande en attente, pin creux (blanc à contour coloré) pour une voiture en route ; l'anneau de pins s'agrandit jusqu'à 16 places. Barre du bas : demandes en attente seulement. Légende et tutoriel mis à jour.
- `GameRecord.currentFormat` passe à 3 (partie en cours d'une version antérieure ignorée). Test ajouté : « A car on its way serves its demand ».

## Refonte de la carte (0.6.0)

Inspirée d'une capture de Mini Motorways en semaine 7 fournie par Laurent : on reprend les principes (routes larges et arrondies, autoroutes surélevées, rivière, destinations plus grosses, quartiers mêlés), pas l'apparence. Le style maquette (prairie, champs, arbres) et les couleurs du projet restent.

- **Carte** : 32 × 22 cases (`GameMap.generateTerrain`), une rivière d'un bord à l'autre (`GameMap.river`, `makeRiver` : tronçons droits de 3 à 7 cases, coudes à angle droit de 1 à 3 cases, près du milieu), un lac sur 60 % des cartes, une chaîne de montagnes par 300 cases. Une diagonale ne peut pas passer entre deux cases d'eau (raison `.terrain`).
- **Zone ouverte** (`GameMap.playArea`, `CellRect`) : 20 × 14 cases au centre au départ, +2 en largeur et en hauteur chaque semaine (`GameRules.playArea(week:)`), toute la carte en semaine 7. Bâtiments et routes seulement dedans (raison `.outsideMap`). La caméra cadre la zone (`MapCamera.setFocus`) ; le reste est grisé avec un cadre en pointillé.
- **Destinations** sur un lot de 2 × 2 cases (`Destination(corner:entrance:color:)`, `covers`, `cells`, `distance(to:)`) : bâtiment et parking, une seule entrée (le nœud du moteur), les trois autres cases fermées aux routes (`isClosedLotCell`). Emplacement : balayage de tous les lots libres de la zone (`spotForDestination`), à 2 cases des maisons et 3 des autres lots, de préférence à 5 cases ou plus des autres destinations et à 6 cases des maisons de la couleur. Pins sur le toit (`MapPieces.roofPins`) : blanc = en attente, contour = voiture en route.
- **Couleurs** : 6 (`purple`, `teal` ajoutées), nouvelles couleurs aux jours 2, 5, 9, 15, 22. **Destinations supplémentaires** : jour 8 puis tous les 6 jours, pour la couleur qui a le plus de maisons par destination. Sans place, nouvel essai 20 s plus tard (`nextDestinationAttempt`) au lieu de perdre la couleur. La demande d'une maison reliée est partagée entre les destinations de sa couleur qu'elle atteint (une 2e destination ne double pas la demande).
- **Quartiers** (`spotForHouse`) : 3 fois sur 4, une maison rejoint un quartier de sa couleur de moins de 6 maisons (`neighbourhoodSize`), à côté d'une maison, de préférence dans l'alignement et le long d'une route ; sinon un nouveau quartier démarre à 3-10 cases d'une destination de sa couleur, à 3 cases de toute maison. Une case d'écart entre couleurs différentes, jamais de bloc de 2 × 2 maisons, toujours une case libre ou une route à côté de chaque maison. Maison suivante : couleur qui a le moins de maisons par destination.
- **Autoroutes surélevées** (`Motorway`, `RoadNetwork.addLink`, `Simulation.addLink`) : une liaison entre deux cases de terre éloignées de 3 à 10 cases, qui passe au-dessus de tout et ne rejoint les rues qu'à ses deux bouts (échangeurs). Courbe de Bézier quadratique ; le renflement (`bend`, en cases, au dixième, au plus un quart de la distance) vient du point du geste le plus éloigné de la ligne droite. Pour le moteur, une voie de la longueur de la courbe, à 90 km/h. Inventaire en autoroutes entières (`Inventory.motorways`), récompense « 1 autoroute ». Aucun bâtiment n'apparaît sous une autoroute. Gomme : `GameSession.road(near:)` cherche d'abord les autoroutes.
- **Dessin des routes** (`RoadGeometry`) : asphalte de 0,42 case (0,32 avant), virages arrondis aux cases à deux rues qui ne vont pas tout droit (courbe à 0,5 case du centre, 0,38 pour un virage serré). Le moteur garde ses voies droites ; l'instantané donne la voie et la position de chaque voiture (`VehicleDot.lane`, `position`) et `RoadGeometry.place` la pose sur la courbe. Carrefours, impasses et allées restent droits. Autoroutes dessinées au-dessus de tout, avec ombre portée, bords jaunes et échangeurs ronds ; leurs voitures passent au-dessus.
- **Rivière** dessinée comme une bande à coudes arrondis fusionnée avec les lacs (`MapDecor.riverLine`).
- **Stock** : +8 tronçons par jour (6 avant ; Difficile 6), 2 ponts au départ. Prototype Python (10 cartes, joueur glouton qui relie chaque maison au réseau de sa couleur, ponts illimités) : tronçons nécessaires d'environ 20-30 (jour 2), 35-45 (jour 4), 55-70 (jour 7), 90-125 (jour 14), 300-330 (jour 49) ; 11-13 destinations et environ 140 maisons en semaine 7, 90 % des maisons ont une voisine de leur couleur.
- **Sauvegarde** : `GameRecord.currentFormat` = 4, action `buildMotorway(Motorway)`. Une partie en cours d'une version antérieure est ignorée.

## Lisibilité et terrain (0.7.0)

D'après deux autres captures de Mini Motorways fournies par Laurent (une carte pastel avec trois autoroutes et Rio). Les principes sont repris, l'apparence reste celle du projet.

- **Types de carte** (`MapKind`, `GameMap.kind`, premier tirage de la graine) : rivière (la 0.6.0), côte (mer le long d'un grand côté, profondeur de 3 à 5 cases qui varie d'une case à la fois, `addSea`), baie (mer de 2 à 3 cases et une baie en demi-ellipse de 4 à 8 cases de large qui entre de 40 à 50 % dans les terres, `addBay`), lacs (trois lacs). Chaque carte a une ou deux collines de 12 à 28 cases (`addHill`, croissance aléatoire) et une petite par 600 cases. Jusqu'à 20 essais pour que la zone de départ (20 × 14 au centre) ait au moins 62 % de terre. Sur 40 graines : 16 baies, 10 lacs, 7 rivières, 7 côtes. Le titre du type de carte s'affiche en fin de partie.
- **Collines** : terrain `mountain` dessiné en trois terrasses vertes qui suivent le contour (disques fusionnés comme les lacs, par distance au bord), ombre portée, arbres sur les pentes, pics rocheux enneigés sur le cœur des grandes collines seulement (`MapDecor.hillLevels`, `hillTrees`, `peaks`). La mer continue au-delà du bord de la carte (pas de plage sur le bord).
- **Tunnels qui tournent** : à l'intérieur d'une colline, un tunnel peut changer de direction, sans repasser par une case (`runVisited`), 8 cases au plus (`RoadPlanner.maxTunnelCells`). Les virages dans un tunnel restent dessinés en tunnel. **Ponts** : toujours en ligne droite (droite ou diagonale), jusqu'à 7 cases (`maxBridgeCells`, 4 avant).
- **Quartiers plus denses** : l'accès d'une maison se fait par un de ses quatre côtés (plus en diagonale) ; la règle « pas de bloc de 2 × 2 maisons » disparaît, d'où des blocs dos à dos sur deux rangs, jamais trois (le rang du milieu n'aurait aucun côté libre). Une case qui touche deux maisons du quartier est légèrement préférée.
- **Alerte de débordement** (`MapPieces.overflowAlert`, `overflowArrow`) : un repère rouge de taille fixe (34 points) avec un point d'exclamation et l'anneau du compte à rebours, au-dessus de la destination ; si elle est hors de vue, un badge rouge au bord de l'écran avec une flèche vers elle. Dessinés après tout le reste.
- **Barre d'outils** (`GameView`) : en haut à droite, score, demandes en attente (rouge en cas de débordement) et horloge de la semaine (`WeekClock` : arc qui se remplit jusqu'à la récompense, jour LUN à DIM, numéro de semaine ; `GameModel.weekProgress`) ; à droite, les quatre outils en boutons ronds ; en bas, une tuile par stock (`InventoryItem`, dessin de la légende, compteur), qui choisit l'outil : Routes, Ponts et Tunnels → Construire ; Autoroutes → mode autoroute (remplace l'interrupteur) ; Giratoires et Feux → Équiper. Le sélecteur d'outils et la ligne de texte d'inventaire disparaissent.
- **Voitures garées** : jusqu'à deux devant chaque maison (`HouseStatus.carsAtHome`), et dans les places des parkings pendant leurs 4 s d'arrêt (`DestinationStatus.parked`, jusqu'à 10).
- **Numéros d'autoroute** (`MapPieces.motorwayShield`, dans l'ordre de construction) au milieu de chaque autoroute ; **impasses en raquette** (`RoadGeometry.deadEnds` : une seule rue, pas de bâtiment) avec un petit îlot planté.
- **Sauvegarde** : `GameRecord.currentFormat` = 5 (la génération de carte change).
- Prototype Python (10 cartes des quatre types, joueur glouton) : 6 couleurs, 7 à 11 destinations et environ 140 maisons en semaine 7 ; tronçons nécessaires proches de la 0.6.0 (environ 60-68 au jour 7, 105-116 au jour 14) ; moins de destinations sur les cartes côte et baie, faute de terre libre.

## Consommation d'énergie (0.7.1)

Audit du code de la 0.7.0 (sans mesure sur appareil). Constats, du plus coûteux au moins coûteux, et corrections :

| Constat (0.7.0) | Correction (0.7.1) |
|---|---|
| Toute la carte redessinée à chaque image (environ 30 par seconde) : décor (≈ 1 400 touffes, taches en dégradé, eau, collines, forêts), routes, ~140 maisons à une douzaine d'ordres de dessin chacune, lots | Carte en couches (`GameCanvas`) : `MapGroundLayer` (tout ce qui est immobile, vue `Equatable` comparée sur `GameModel.groundVersion`, la caméra et la grille) n'est redessinée que lorsqu'elle change ; `MapLiveLayer` ne dessine que ce qui bouge |
| La nuit, un dégradé radial par maison, par destination et par voiture | `NightShade` (multiplié) et `NightLights` (ajouté) : fenêtres et phares en deux remplissages groupés chacun |
| Voitures garées (3 remplissages chacune), pins (3 par pin), bouchons (un trait par voie) | `MapPieces.CarBatch` (toutes les voitures en 5 remplissages), pins d'un toit en 4 appels, bouchons groupés en 6 niveaux, reflets en 3 |
| Boucle réveillée 60 fois par seconde, même en pause, sur la carte de récompense, en fin de partie ou hors écran | 30 images par seconde au plus (le pas de simulation est 1/30 s), 20 en mode économie d'énergie ou si l'appareil chauffe (`thermalState` sérieux ou critique) ; 4 réveils par seconde quand rien ne bouge (`GameModel.isActive` suit `scenePhase`) ; même chose pour le banc d'essai |
| Toutes les propriétés observées réassignées à chaque pas (statuts, score, stock…) : SwiftUI réévalue les vues, la barre d'outils comprise | Assignation seulement si la valeur change ; horloge de la semaine par pas de 1/500 de semaine ; `GameCanvas` lit lui-même l'instantané, donc `GameView` n'est plus réévaluée à chaque image |
| Départs en attente comptés maison par maison (`pendingTrips(at:)` × ~140 à chaque image) | `Simulation.pendingTripsByOrigin()` en une passe |
| Sauvegarde toutes les 10 s simulées | Toutes les 30 s (plus après chaque action et à la sortie de l'écran) |

Estimation sur le code : environ 3 000 ordres de dessin par image en fin de partie avant, environ 150 après (hors déplacement de la caméra, où la couche immobile est redessinée à chaque image du geste). Mode économie d'énergie : ambiance coupée (nuit, nuages, reflets), 20 images par seconde. Ce qui était déjà sobre : la simulation elle-même, aucun réseau ni localisation, sons en session `.ambient`, mise en veille de l'écran laissée au système.

Mesure sur appareil sans Mac : Réglages > Batterie (activité par app) après une session de même durée, luminosité fixe ; comparer 0.7.0 et 0.7.1, ambiance activée ou non. Piste suivante si besoin : MetricKit (`MXMetricManager`, rapports quotidiens de processeur, d'affichage et de temps d'exécution) affiché dans les réglages.

## Maisons inaccessibles (0.7.2)

Constat de Laurent sur iPad (0.7.x, qui compile et tourne) : une maison rose collée au bord haut de la zone ouverte, dont le seul côté libre était une case enfermée entre le bord et deux maisons ; aucune route ne pouvait l'atteindre.

- Cause : la règle de la 0.7.0 vérifiait seulement qu'une maison avait un côté libre, pas que ce côté menait au reste de la carte.
- `GameMap.canBeReached(_:blocked:occupied:network:diagonally:)` : depuis un côté libre (les quatre côtés pour une maison, les huit pour l'entrée d'une destination), une recherche en largeur en ligne droite et en diagonale doit atteindre au moins `minimumRoom` = 12 cases libres ou une route existante, sans traverser de bâtiment, d'eau, de colline ni le bord de la zone ouverte (indépendant des ponts et tunnels en stock).
- `fitsHouse` : la maison doit être atteignable, et les maisons à 2 cases ou moins encore sans route doivent le rester. `spotForDestination` : l'entrée doit être atteignable, et les maisons sans route à 4 cases ou moins du lot doivent le rester. `buildingCells()` est calculé une fois par recherche d'emplacement.
- Prototype Python : avec l'ancienne règle, 11 maisons inaccessibles dans 6 parties sur 30 (21 jours sans route) ; avec la nouvelle, aucune sur 60 parties (30 sans route, 30 avec le joueur automatique, 49 jours).
- `GameRecord.currentFormat` = 6 (le placement change : une partie en cours d'une version antérieure est ignorée). Tests : « A house is never shut in », et vérification d'accessibilité de chaque bâtiment dans le test des quartiers.

## Choix de la récompense (0.7.3)

Retour de Laurent : les récompenses « annoncées » n'arrivaient pas dans la barre du bas. Après vérification du circuit (choix, inventaire, affichage, sauvegarde), ce n'était pas un bug : la carte de fin de semaine propose deux récompenses et n'en donne qu'une, ce qui n'était pas assez clair.

- Carte de récompense : « Prends une seule récompense parmi ces deux », chaque option avec le dessin de sa tuile (`Reward.item`, `InventoryItem.picture`), un bouton « Prendre » et « ou » entre les deux, puis « Elle s'ajoute à la tuile du même nom, en bas de l'écran ».
- Après le choix, la tuile qui a reçu la récompense brille en jaune et grossit pendant 4 s (`GameModel.highlightedItem`) ; la barre défile pour l'amener à l'écran (`ScrollViewReader`).
- Textes des récompenses Ponts et Tunnels mis à jour (7 et 8 cases, tunnels qui tournent), légende et tutoriel.
- Aucune règle ni format de sauvegarde changé (6). Si Laurent préfère recevoir les deux récompenses, c'est une ligne dans `GameSession.chooseReward` (ou un réglage réservé au mode Détendu).

## Récompenses adaptées à la carte (0.7.4)

Remarque de Laurent : proposer des tunnels en semaine 2 sur une carte presque sans colline ne sert à rien.

- `GameSession.offerRewards` tire deux récompenses différentes au hasard **pondéré** par `rewardWeight(_:)` (poids 0 : jamais proposée) :
  - ponts et tunnels : selon `housesCutOff()`, le nombre de maisons dont la ligne droite vers la destination de leur couleur la plus proche traverse de l'eau (ou une colline). 0 maison : jamais proposé ; sinon 0,25 + 0,22 par maison, au plus 2 (environ 0,5 pour une maison, 2 à partir de huit) ;
  - giratoires et feux : 1 à 2 selon les carrefours de trois routes ou plus encore sans équipement (0,3 s'il n'y en a aucun) ;
  - autoroute : 1 ; tronçons : 1, ou 2 s'il en reste moins de 15 ;
  - chaque exemplaire déjà en stock divise le poids (1 / (1 + 0,6 par exemplaire)), sauf pour les tronçons.
- Un simple comptage des cases de colline ou d'eau dans la zone ouverte ne suffisait pas : presque toutes les cartes en ont au moins six dès la semaine 2. Prototype Python (40 parties, sans route) : tunnels utiles en semaine 2 dans 57 à 85 % des cartes selon le type, souvent pour une seule maison (poids faible), dans toutes en semaine 7 ; ponts rarement utiles au début sur les cartes côte (14 % en semaine 2).
- Textes : carte de récompense et légende. `GameRecord.currentFormat` = 7 (le tirage change). Test « Rewards fit the map ».

## Équilibrage (0.7.5)

Constat de Laurent (iPad, 0.7.4) : impossible de dépasser la semaine 2, des destinations débordent sans bouchon et aucun équipement n'y change rien.

- Cause, arithmétique : depuis la 0.6.0 les quartiers apparaissent à 3-10 cases de leur destination et les routes font des détours. Distance médiane maison-destination par la route : environ 700 m (80e centile 1,1 km), soit un aller-retour de 3 à 4 minutes. Avec 0,6 demande par minute et par maison (jusqu'à 0,9 avec la croissance) et 2 voitures, il faudrait un aller-retour de moins de 2 minutes.
- Modèle de file d'attente (`proto/balance.py`) : chaque destination reçoit ses pins, servis par les voitures des maisons de sa couleur (la plus proche disponible), sur les routes du joueur automatique, sans aucun bouchon (aller = 14 s + distance à 8 m/s ; parking 4 s). 20 cartes, 49 jours :

| Règles | Fluide : parties perdues | Voitures 20 % plus lentes |
|---|---|---|
| 0.7.4 : 0,6/min, +4 %/jour plafonné à 1,5, 2 voitures, quartiers à 3-10 cases | 20/20, jour médian 11-12 | 20/20, jour médian 10 |
| 0,3/min, +3 %/jour plafonné à 1,5, 3 voitures, quartiers à 3-7 cases (0.7.5) | 0/20 | 2/20, pas avant le jour 39 |
| 0,3/min, +4 %/jour plafonné à 1,6, 3 voitures | 1/20 (jour 47) | 4/20 |
| 0,35/min, +3 %/jour plafonné à 1,4, 3 voitures | 0/20 | 4/20 |

- Retenu : `pinsPerMinutePerHouse` 0,3 ; `demandGrowthPerDay` 0,03 ; `maximumDemandGrowth` 1,5 (atteint au jour 18) ; `carsPerHouse` 3 ; nouveaux quartiers à 3-7 cases d'une destination de leur couleur (`spotStartingNeighbourhood`). Détendu et Difficile deviennent relatifs : 0,75 et 1,3 fois la demande normale. Trois voitures garées dessinées devant les maisons ; légende (« 3 par maison »).
- Deux défauts du joueur automatique du prototype, corrigés avant de conclure : il ne reliait pas les destinations supplémentaires, et il préférait de très longs détours sur les routes existantes à quelques tronçons neufs (route existante comptée à 35 % au lieu de presque rien).
- `GameRecord.currentFormat` = 8 (partie en cours d'une version antérieure ignorée).

## Marges et récompenses (0.7.6)

Retour de Laurent (0.7.5) : semaine 11 atteinte, mais (1) le badge du score et de l'horloge masquait des maisons et des routes dans le coin de la carte ; (2) aucune autoroute proposée en 11 semaines, et 313 tronçons accumulés alors que la carte était pleine.

- **Marges de la caméra** (`MapCamera.setMargins`, `origin`) : à zoom 1, la zone ouverte tient dans la vue moins 66 points en haut (score, horloge), 76 à droite (outils), 10 ailleurs ; zoomé, on peut toujours amener un bord de la zone jusqu'à la marge, donc sortir de sous les commandes ce qui s'y trouve. Marges posées par `MapCamera.setFocus(area:)` (`GameModel.swift`) ; `MapFrame` utilise `camera.origin`. Sans marge (tests), comportement inchangé.
- **Autoroute garantie** : `GameRules.motorwayEvery` = 3 ; si les deux semaines précédentes n'en ont pas proposé, une autoroute fait partie des deux récompenses (`roundsWithoutMotorway`). Son poids passe de 1 à 1,5.
- **Tronçons en récompense** selon le stock : poids 2 sous 15, 1 jusqu'à 60, 0,3 jusqu'à 150, jamais au-delà.
- `GameRecord.currentFormat` = 9. Tests : « Margins keep the focus clear of the controls », « A motorway is offered at least every third week ».

## État des versions

### 0.1.0 (20 novembre 2026) : moteur et banc d'essai

Livré, **rien encore vérifié sur Codemagic ni sur appareil** (pas de compilateur Swift côté Claude) :

- Moteur `TrafficEngine` complet et 29 tests : IDM, réseau, anneau (écoulement libre, bouchon fantôme, diagramme fondamental), carrefours (trafic léger, saturation de la priorité, giratoire meilleur, arrêt au feu rouge, pas de blocage du carrefour), itinéraires (travaux, route fermée, report de trafic), simulation (vitesse limite, attente au départ, reproductibilité, côté droit, ville chargée sans collision).
- Appli banc d'essai : expériences Anneau (curseur 20 à 220 voitures, couleur selon la vitesse), Carrefour (priorité, feux ou giratoire, curseur de demande en direct), Petite ville (giratoire, deux feux, diagonale, curseur de demande) ; option « Conducteurs imparfaits » ; vitesse ×1 à ×8 ; pause et avance d'une seconde ; mesures en direct. Mise en page côte à côte sur iPad, empilée sur iPhone.
- Codemagic, icône provisoire (carrefour en T et quatre voitures), privacy manifest sans API à justifier.

### 0.2.0 (20 novembre 2026) : carte du jeu et tracé des routes

Livré, **rien encore vérifié sur Codemagic ni sur appareil** (0.1.0 non plus au moment de la livraison) :

- Moteur : `RoadNetwork.removeRoad` (voies désactivées, identifiants jamais réutilisés), `RoadSegment`, `Simulation.addRoad`, `removeRoad` et `setControl` en cours de simulation, conducteurs renvoyés chez eux (`vehiclesSentHome`), plafond de départs en attente par origine (`maxPendingTripsPerOrigin`). 7 tests ajoutés.
- Nouveau module `GameCore` et 14 tests : génération de carte, chemin de cases, planificateur de routes, gomme, caméra, session de jeu.
- Appli : onglet Carte (outils Construire, Effacer, Déplacer ; stock, voitures, attentes, arrivées ; menu Nouvelle carte, Trafic, Vitesse, Afficher les bouchons ; retours haptiques à la construction, à l'effacement et au blocage), onglet Banc d'essai inchangé.

### 0.3.0 (20 novembre 2026) : la partie

Livré, **rien encore vérifié sur Codemagic ni sur appareil** (0.1.0 et 0.2.0 non plus au moment de la livraison) :

- Moteur : événements d'arrivée (`takeArrivals`), création de nœud en cours de partie (`node(at:)`), test d'accessibilité (`canReach`). 2 tests ajoutés.
- `GameCore` : `GameRules`, génération du seul terrain (`generateTerrain`), recherche d'emplacements pour les nouveaux bâtiments, `GameSession` réécrite (bâtiments progressifs, demandes, voitures par maison, allers-retours, compte à rebours, défaite, jours, bonus de stock). Tests de session réécrits (6).
- Appli : pins autour des destinations, anneau rouge du compte à rebours, points d'attente sur les maisons, score, stock, voitures et demandes en bas, semaine et jour en titre, carte de fin de partie avec record, nouvelle partie sur une carte aléatoire.

### 0.4.0 (20 novembre 2026) : progression

Les versions 0.1.0 à 0.3.0 ont été compilées et installées avec succès (groupe Codemagic `app_store_3`). La 0.4.0 n'est pas encore vérifiée.

- Moteur : `RoadNetwork.kind(of:)`, `RoadNetwork.control(at:)`.
- `GameCore` : planificateur avec ponts, tunnels et type de route (`Crossing`, nouvelles raisons de blocage), `Inventory`, `Reward`, phase `.choosingReward`, construction et effacement des ouvrages, autoroutes, `equip`, `junctionControl`. 8 tests ajoutés.
- Appli : outil Équiper et sa fenêtre de choix, interrupteur Autoroute, ligne d'inventaire, carte de récompense, nouveaux dessins de routes et d'équipements.

### 0.4.1 (20 novembre 2026) : version esthétique

Aucune règle ni aucun moteur modifié. Nouveau fichier `App/MapDecor.swift`, `App/Views/GameCanvas.swift` réécrit, `GameModel` et `GameView` ajustés (décor, interrupteur Ambiance). Non vérifiée sur Codemagic au moment de la livraison.

### 0.5.0 (20 novembre 2026) : sons, réglages, sauvegarde

Non vérifiée sur Codemagic au moment de la livraison. Types rendus `Codable` (GridPoint, RoadSegment, RoadKind, JunctionControl, RoadPlan, Crossing, BlockReason, Inventory, GameRules) ; `GameSession.stepCount`, `record`, `replay(_:upTo:)` ; 1 test ajouté. Appli : `SoundPlayer`, `SettingsView`, `Difficulty`, sauvegarde et reprise dans `GameModel`, carte de reprise, haptique conditionnelle.

### 0.5.1 (20 novembre 2026) : légende et tutoriel

Non vérifiée sur Codemagic au moment de la livraison. Aucun changement de moteur ni de règles. Nouveaux fichiers `MapPieces.swift`, `LegendView.swift`, `TutorialView.swift` ; `GameCanvas` utilise `MapPieces` (rendu identique) ; `GameView` : bouton « ? », entrées Légende et Tutoriel, pause pendant l'aide.

### 0.5.2 (20 novembre 2026) : équilibrage

Non vérifiée sur Codemagic au moment de la livraison. Placement des maisons, demande des maisons reliées, stock, format de sauvegarde 2, contour des lacs, semaine et jour dans la barre du bas. 2 tests ajoutés (suite « Balance ») : 66 tests en 16 suites.

### 0.5.3 (20 novembre 2026) : couleur des voitures au retour

La 0.5.2 (avec `import Foundation` dans les tests) a été compilée et installée. Correctif : une voiture qui rentre chez elle roule vers une maison, absente de la table des couleurs ; elle était donc dessinée en bleu (couleur par défaut), d'où l'impression que des voitures bleues desservaient des bâtiments orange. `GameSession.color(ofBuildingNode:)` donne aussi la couleur des maisons ; `GameModel.buildingColors()` couvre destinations et maisons. Test « Cars take the colour of their destination » complété.

### 0.5.4 (20 novembre 2026) : demande et débordement

La 0.5.3 a été installée. Débordement sur les seules demandes en attente, croissance de la demande plafonnée, pins pleins et creux. 67 tests en 16 suites. Non vérifiée sur Codemagic au moment de la livraison.

### 0.6.0 (21 novembre 2026) : refonte de la carte

La 0.5.4 n'avait pas encore été vérifiée sur Codemagic au moment de cette livraison. Voir « Refonte de la carte (0.6.0) ». Moteur : `RoadSegment.isLink`, `RoadNetwork.addLink`, `Simulation.addLink`, `VehicleDot.lane` et `position`. Nouveaux fichiers `App/RoadGeometry.swift` et `GameCore/Motorway.swift`. 9 tests ajoutés (liaisons, rivière, entrée des lots, zone ouverte, diagonale sur l'eau, cadrage de la caméra, sens du renflement, voitures sur l'autoroute, destination supplémentaire) ; test de l'autoroute réécrit ; « New houses grow close to their destination » remplacé par un test des quartiers : 76 tests en 16 suites. Aperçus approximatifs rendus en Python (PIL) avant livraison.

### 0.7.0 (21 novembre 2026) : lisibilité et terrain

Livrée avant la vérification de la 0.6.0 sur Codemagic (choix de Laurent). Voir « Lisibilité et terrain (0.7.0) ». Aucun changement du moteur de trafic. Tests : test de la rivière remplacé par « Each kind of map » (24 graines) et « The four kinds of map all come up », ajout de « A tunnel may turn inside a hill » et « Houses stand back to back two deep », « Bridges go straight » passe à 7 cases, voitures garées vérifiées dans « Once connected » : 79 tests en 16 suites.

### 0.7.1 (21 novembre 2026) : consommation d'énergie

Voir « Consommation d'énergie (0.7.1) ». Aucun changement de règles ni de format de sauvegarde (5). `GameCanvas.swift` réécrit en couches, `MapPieces` (`lotLayout`, `houseBody`, `houseCars`, `houseWaiting`, `CarBatch`), `GameModel` (boucle, `groundVersion`, `roundabouts`, `glints`, `lowPower`, `isActive`), `BenchModel`, `MapDecor.glints(awayFrom:)`, `Simulation.pendingTripsByOrigin()`, texte des réglages.

### 0.7.2 (21 novembre 2026) : maisons inaccessibles

La 0.7.x compile et tourne sur iPad. Correctif du placement des bâtiments (voir « Maisons inaccessibles (0.7.2) »). 80 tests en 16 suites.

### 0.7.3 (21 novembre 2026) : choix de la récompense

Voir « Choix de la récompense (0.7.3) ». Fichiers : `GameModel.swift`, `GameView.swift`, `LegendView.swift`, `TutorialView.swift`.

### 0.7.4 (21 novembre 2026) : récompenses adaptées à la carte

Voir « Récompenses adaptées à la carte (0.7.4) ». 81 tests en 16 suites. Premier passage Codemagic : le jeu compile, le test « Rewards fit the map » ne compilait pas (quantités manquantes sur les récompenses), corrigé.

### 0.7.5 (22 novembre 2026) : équilibrage

La 0.7.4 compile et tourne. Voir « Équilibrage (0.7.5) ».

### 0.7.6 (22 novembre 2026) : marges et récompenses

La 0.7.5 compile et tourne : semaine 11 atteinte. Voir « Marges et récompenses (0.7.6) ».

## Pièges connus et règles

- Codemagic refuse les noms de groupe `app_store` et `app_store_2` (déjà pris par les autres applis) : Traffic Simulation utilise `app_store_3`.
- Dépôt sur GitHub par glisser-déposer : environ 100 fichiers maximum par envoi ; les fichiers `.gitignore` et `.gitattributes` peuvent être masqués dans l'Explorateur Windows.
- Un fichier qui utilise `JSONEncoder`, `JSONDecoder`, `Date` ou `FileManager` doit faire `import Foundation` lui-même (tests compris) : l'import de `TrafficEngine` ou `GameCore` ne suffit pas (erreur « cannot find 'JSONEncoder' in scope » en 0.5.2).
- Les cas de `Reward` portent leur quantité : écrire `.tunnels(1)`, pas `.tunnels` (erreur « member 'tunnels' expects argument of type 'Int' » dans les tests de la 0.7.4).
- Avant de changer la demande, le nombre de voitures ou la distance des quartiers, refaire tourner `proto/balance.py` (modèle de file d'attente sur les routes du joueur automatique) : une partie sans bouchon doit tenir au moins 7 semaines.
- Le compteur `safetyInterventions` doit rester à 0 : une valeur positive signale un défaut du modèle de conduite (chevauchement ou franchissement de ligne d'arrêt corrigé de force).
- Dans le moteur, ne jamais parcourir un `Set` ou un `Dictionary` d'une façon qui influence la simulation (ordre aléatoire d'un lancement à l'autre) : trier d'abord.
- Tout ce qui change l'aspect de la partie immobile de la carte (décor, routes, bâtiments, giratoires, zone ouverte) doit incrémenter `GameModel.groundVersion`, sinon `MapGroundLayer` garde l'ancien dessin (c'est fait dans `updateScenery` et `equip`).
- À chaque livraison : incrémenter `MARKETING_VERSION`, donner la liste exacte des fichiers et le message de commit, indiquer quoi vérifier dans Codemagic et sur l'appareil.

## Prochaine étape

Compiler 0.6.0 et 0.7.0 sur Codemagic (les deux n'ont jamais été compilées). Vérifier sur appareil la barre d'outils sur iPhone (place des tuiles et du rail d'outils), l'alerte hors écran, les tunnels qui tournent, les quatre types de carte. Puis vérifier la 0.6.0 sur appareil : lisibilité de la carte 32 × 22 sur iPhone (zoom nécessaire), virages et voitures sur les courbes, geste de l'autoroute, rythme d'apparition des quartiers et des destinations, stock. Ensuite : équilibrage, performances du rendu si besoin, musique d'ambiance, défi quotidien à graine fixe, statistiques de fin de partie.

## Ancienne prochaine étape (pour mémoire)

Phase 4b (0.5.0) : sons (construction, effacement, livraison, alerte de débordement), réglages (vitesse, sons, haptique, affichage des bouchons, difficulté), sauvegarde et reprise de la partie en cours. Équilibrage des règles d'après les essais sur appareil.
