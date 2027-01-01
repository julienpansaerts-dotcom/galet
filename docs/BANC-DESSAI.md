# Monter le banc d'essai

À faire deux fois, une par personne. Aucune soudure si les cartes sont achetées avec leurs broches soudées.
**Pas de batterie pour l'instant** : la carte est alimentée par son câble USB-C.

## Branchements

| Pièce | Broche de la carte | Autre fil |
|---|---|---|
| Bouton « boule 1 » | `D1` | `GND` |
| Bouton « boule 2 » | `D2` | `GND` |
| Bouton « boule 3 » | `D3` | `GND` |
| Capteur magnétique (reed, *normalement ouvert*) | `D0` | `GND` |
| Module vibreur, `IN` ou `SIG` | `D6` | |
| Module vibreur, `VCC` | `3V3` | |
| Module vibreur, `GND` | `GND` | |

Le module vibreur doit avoir son transistor intégré (trois broches). Un moteur nu, à deux fils, abîmerait la carte.

L'aimant près du capteur veut dire « écouteur rangé ». L'éloigner, c'est sortir l'écouteur.

## Installer le programme

1. Relier la carte à un ordinateur en USB-C.
2. Appuyer **deux fois vite** sur le petit bouton `RST`. Un disque nommé `XIAO-BOOT` (ou `XIAO-SENSE`) apparaît.
3. Y glisser `galet.uf2`. La carte redémarre toute seule.

Le fichier est dans l'onglet *Actions* de GitHub, au bas de la dernière exécution de « Bracelet ».

## Essayer avec l'iPhone, sans notre app

Avec l'app gratuite **nRF Connect** :

1. Chercher `Galet` et s'y connecter ; la LED bleue s'allume.
2. Dans le service `EEE22279-0001…`, s'abonner à `…0002…` et accepter le jumelage.
3. Maintenir la boule 3 : un coup de vibreur, et le message `01 03 …` arrive. Relâcher : `02 03 …`.
4. Aimant en place, écrire `0103` dans `…0003…` : la carte vibre jusqu'à ce que l'aimant s'éloigne.

Sans iPhone : dans un moniteur série (115200), taper `3` fait sonner la boule 3, et `0` la fait taire.
