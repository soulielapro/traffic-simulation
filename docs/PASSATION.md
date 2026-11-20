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
4. Progression par semaines et récompenses (ponts, giratoires, feux, autoroutes), sons, réglages, sauvegarde.
5. Ajouts : défi quotidien à graine fixe, bac à sable, éditeur de cartes, météo et travaux, statistiques, mode daltonien, retour haptique.

## Architecture

```
traffic-simulation/
├── App/                          # appli SwiftUI, deux onglets : Carte et Banc d'essai
│   ├── TrafficSimulationApp.swift
│   ├── GameModel.swift           # partie en cours : boucle, gestes, outils, caméra
│   ├── BenchModel.swift          # banc d'essai : boucle, choix de l'expérience
│   ├── NetworkGeometry.swift     # segments des voies en mètres, pour le dessin
│   ├── Views/                    # GameView, GameCanvas, BenchView, ControlsPanel, TrafficCanvas
│   └── Resources/Assets.xcassets # icône provisoire 1024 px, couleur d'accent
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
│   │   ├── RoadPlanner.swift     # cases sous le doigt, plan de construction, gomme
│   │   ├── MapCamera.swift       # zoom et centre, conversions écran-carte
│   │   └── GameSession.swift     # partie : règles (GameRules), bâtiments, demandes, score
│   └── Tests/                    # 55 tests Swift Testing en 12 suites (moteur et jeu)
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
- **Départ** : carte sans bâtiment, puis une destination bleue et deux maisons bleues. Une nouvelle couleur (destination et deux maisons) arrive au début des jours 2, 4 et 7 (4 couleurs au maximum). Une maison supplémentaire apparaît environ toutes les 45 s, pour la couleur qui en a le moins, de préférence à 3 à 8 cases de sa destination, jamais sur une route ni dans l'eau.
- **Demandes** : chaque destination reçoit des demandes (pins) au rythme de 0,6 par minute et par maison de sa couleur, +12 % par jour, la première 20 s après son apparition. Pour chaque demande, une voiture part de la maison la plus proche de la même couleur qui a encore une voiture chez elle (2 par maison) et une route jusqu'à la destination. Arrivée, elle marque 1 point, reste garée 4 s, puis rentre.
- **Défaite** : dès 8 demandes non servies (en attente ou voiture en route), le compte à rebours de la destination démarre (anneau rouge). S'il atteint 60 s, la partie est perdue. Il repart de zéro si la destination redescend sous 8.
- **Stock** : 30 tronçons au départ, +10 chaque nouveau jour (en attendant les récompenses hebdomadaires).
- **Record** : meilleur score gardé dans `UserDefaults` (clé `bestScore`), d'où la déclaration UserDefaults (raison CA92.1) dans le privacy manifest.
- Le menu Trafic de la 0.2.0 a disparu : le trafic vient maintenant des demandes.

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

## Pièges connus et règles

- Codemagic refuse les noms de groupe `app_store` et `app_store_2` (déjà pris par les autres applis) : Traffic Simulation utilise `app_store_3`.
- Dépôt sur GitHub par glisser-déposer : environ 100 fichiers maximum par envoi ; les fichiers `.gitignore` et `.gitattributes` peuvent être masqués dans l'Explorateur Windows.
- Le compteur `safetyInterventions` doit rester à 0 : une valeur positive signale un défaut du modèle de conduite (chevauchement ou franchissement de ligne d'arrêt corrigé de force).
- Dans le moteur, ne jamais parcourir un `Set` ou un `Dictionary` d'une façon qui influence la simulation (ordre aléatoire d'un lancement à l'autre) : trier d'abord.
- À chaque livraison : incrémenter `MARKETING_VERSION`, donner la liste exacte des fichiers et le message de commit, indiquer quoi vérifier dans Codemagic et sur l'appareil.

## Prochaine étape

Phase 4 : progression et finitions. Récompense de fin de semaine au choix (tronçons, pont, giratoire, feux, autoroute), pose des giratoires et feux (déjà gérés par le moteur via `setControl`), ponts et tunnels sur l'eau et la montagne, sons, réglages, sauvegarde de la partie en cours. Équilibrage des règles après les premiers essais sur appareil.
