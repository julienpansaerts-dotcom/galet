# Messages entre le bracelet et l'iPhone

Bluetooth LE. Le bracelet s'annonce sous le nom `Galet`. Tout est chiffré : l'iPhone demande le jumelage au premier
accès. Identifiants : `EEE22279-xxxx-432B-9769-4EB3735AE2C2`.

| Rôle | `xxxx` | Sens | Contenu |
|---|---|---|---|
| Service | `0001` | | |
| Événement | `0002` | notification | `type, boule, numéro` (3 octets) |
| Ordre | `0003` | écriture | `type, valeur` (2 octets) |
| État | `0004` | lecture | `version, nombre de boules, écouteur sorti (0 ou 1)` |

**Événements** : `1` parole ouverte, `2` parole fermée, `3` écouteur sorti, `4` écouteur rangé, `5` sonnerie refusée.
La boule vaut 0 pour les événements 3 et 4. Le numéro augmente à chaque événement, pour repérer un message perdu.

**Ordres** : `1` sonner pour la boule donnée, `2` faire taire, `3` vibrer N petits coups (5 au maximum).

## Règles du bracelet

- Il faut maintenir une boule 0,6 s avant que la parole s'ouvre ; un petit coup le confirme.
- La parole se ferme au relâchement, ou après une minute.
- La sonnerie s'arrête quand l'écouteur sort, quand on touche une boule (refus), ou après une minute.
- Si l'écouteur est déjà sorti, un appel ne donne que deux petits coups.
- Si l'iPhone s'éloigne, parole et sonnerie s'arrêtent.
