# Galet

Un bracelet talkie-walkie. Chaque boule est une personne : on la maintient, on parle, son bracelet vibre
jusqu'à ce qu'elle sorte l'écouteur de son logement.

```
boule 3 ──Bluetooth──> mon iPhone ──internet──> son iPhone ──Bluetooth──> son bracelet vibre
                          │                         │
                      mon écouteur              son écouteur
```

L'écouteur est un modèle du commerce, relié à l'iPhone. Le bracelet ne transporte jamais le son.
Projet indépendant : il ne partage ni code, ni serveur, ni compte avec une autre app.

## Où on en est

| Partie | État |
|---|---|
| Programme du bracelet | écrit, logique testée, compilé ; pas encore essayé sur une vraie carte |
| App iPhone | à écrire |
| Serveur | à écrire |
| Coque et boules à imprimer | à dessiner d'après les mesures des écouteurs |

## Documents

- [Monter le banc d'essai](docs/BANC-DESSAI.md)
- [Messages entre le bracelet et l'iPhone](docs/PROTOCOLE.md)

## Tester la logique du bracelet

```
g++ -std=c++11 -Wall -Wextra -Werror bracelet/tests/logique_test.cpp -o /tmp/t && /tmp/t
```
