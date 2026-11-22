# Traffic Simulation

Jeu personnel pour iPhone et iPad, inspiré de Mini Motorways, avec une simulation de trafic réaliste (modèle de conduite IDM, carrefours à capacité limitée, remontée de file, itinéraires qui s'adaptent aux bouchons).

- Moteur et règles du jeu : package Swift `Packages/TrafficEngine` (modules `TrafficEngine` et `GameCore`), sans interface, testé par `swift test`.
- Appli : SwiftUI, onglet Carte (la partie) et onglet Banc d'essai (version 0.7.6), avec légende (bouton « ? ») et tutoriel au premier lancement.
- Compilation et envoi sur TestFlight : Codemagic (`codemagic.yaml`), sans Mac. Le projet Xcode est généré par XcodeGen à partir de `project.yml`.
- Mise en route : `docs/MISE-EN-ROUTE.md`. État du projet et choix techniques : `docs/PASSATION.md`.
