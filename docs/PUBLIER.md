# Publier Galet sur TestFlight

Tout se fait depuis un navigateur, sans Mac.

## 1. Le serveur (Supabase)

Crée un **nouveau** projet sur [supabase.com](https://supabase.com/dashboard), région Europe. Note :

- le mot de passe de la base, choisi à la création ;
- la référence du projet (*Project Settings › General › Reference ID*).

L'offre gratuite est limitée à **deux projets actifs**. Si tu les utilises déjà, il faut en mettre un en pause, ou
passer à l'offre payante.

## 2. La clé de notifications Apple (APNs)

Une clé *Team Scoped*, *Sandbox & Production*, sert à toutes les apps d'une équipe : celle d'une app précédente convient,
si tu as gardé son fichier `.p8`. Sinon : [developer.apple.com › Keys](https://developer.apple.com/account/resources/authkeys/list)
› **+** › **Apple Push Notifications service (APNs)**. Le fichier `.p8` n'est proposé qu'une fois.

## 3. Les secrets GitHub

Dans **ce** dépôt, *Settings › Secrets and variables › Actions › New repository secret*. Le dépôt est public, mais les
secrets ne le sont pas. Ne les écris jamais dans un fichier.

| Secret | Valeur |
|---|---|
| `APPLE_TEAM_ID` | identifiant de ton équipe Apple |
| `ASC_KEY_ID` | clé App Store Connect, rôle **Admin** |
| `ASC_ISSUER_ID` | émetteur de cette clé |
| `ASC_KEY_P8` | contenu entier de son fichier `.p8` |
| `APNS_KEY_ID` | identifiant de la clé de l'étape 2 |
| `APNS_KEY_P8` | contenu entier de son fichier `.p8` |
| `SUPABASE_ACCESS_TOKEN` | jeton de ton compte Supabase |
| `SUPABASE_PROJECT_REF` | référence du **nouveau** projet |
| `SUPABASE_DB_PASSWORD` | mot de passe du **nouveau** projet |

## 4. Lancer

1. *Actions › **Serveur** › Run workflow*. Il doit finir en vert.
2. *Actions › **TestFlight** › Run workflow*. **La première fois, il s'arrête exprès**, après avoir créé l'identifiant
   `com.julienpansaerts.galet`.
3. [Identifiers](https://developer.apple.com/account/resources/identifiers/list) › `com.julienpansaerts.galet` :
   vérifie que **Push to Talk** est coché, sinon coche-le et enregistre.
4. [App Store Connect](https://appstoreconnect.apple.com/apps) › **+** › *Nouvelle app* : iOS, français, identifiant
   `com.julienpansaerts.galet`, SKU `galet`. Le nom doit être unique : essaie « Galet Bracelet ».
5. Relance **TestFlight**. Le build apparaît 10 à 30 minutes après.
6. App Store Connect › ton app › **TestFlight** : ajoute-toi en test interne, et l'autre personne en test externe
   (Apple vérifie le premier build) ou en interne si tu l'ajoutes à ton équipe.

## 5. Premier réglage, sur chaque iPhone

1. Entre ton prénom, puis touche **Activer** sous « Active le talkie ».
2. L'un crée un code, l'autre l'entre : chacun apparaît sur une boule de l'autre.
3. *Réglages › Jumeler mon bracelet*, et accepte la demande d'iOS.
4. Relie l'écouteur à l'iPhone dans *Réglages › Bluetooth*.

**Une seule app de talkie-walkie peut être active par iPhone**, c'est une règle d'Apple. Si une autre app utilise ce
système, coupe-le dans celle-ci avant d'activer Galet.

Ne ferme pas Galet en la balayant vers le haut : iOS cesserait de la réveiller.

## En cas de problème

*Réglages › Journal* dans l'app dit ce qui s'est passé, étape par étape. Côté serveur : Supabase › *Edge Functions ›
galet › Logs*, cherche `APNs`.
