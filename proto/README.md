# Prototype Python (équilibrage)

Portage en Python de la génération de carte et du placement des bâtiments de `GameCore`, plus un joueur automatique qui relie chaque nouveau bâtiment au réseau de sa couleur. Sert à vérifier l'équilibre avant de toucher aux règles, faute de pouvoir lancer le jeu sans Mac.

- `gen.py` : terrain (types de carte, rivière, collines), placement des destinations et des maisons, accessibilité, joueur automatique (`simulate`).
- `balance.py` : modèle de file d'attente de la demande sur les routes du joueur automatique, sans bouchon ; donne le jour de la défaite.
- `sweep2.py` : compare plusieurs réglages (demande, croissance, voitures par maison), routes fluides et ralenties de 20 %.

Python 3 seul, aucune bibliothèque : `python3 sweep2.py` (quelques minutes). Le portage suit le Swift de près mais pas au tirage près : les cartes ne sont pas identiques à celles du jeu pour une même graine.
