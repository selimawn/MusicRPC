# MusicRPC

Menu bar app macOS qui affiche le morceau en cours dans **Apple Music** sur **Discord** (Rich Presence), avec pochette, progression et bouton « Écouter sur Apple Music ».

- App **Swift native**, un seul process, pas d'Electron. Empreinte mémoire mesurée : **28 Mo** (footprint), ~100 Mo de RSS partagé.
- Lecture d'Apple Music via `osascript` (JavaScript for Automation).
- RPC Discord en direct sur le socket Unix local.
- Pochette récupérée depuis l'API iTunes ; Discord la signe lui-même via une URL externe, donc **aucun token ni secret**.
- Client ID Discord par défaut : `1579233188771930112` (app « MusicRPC »).

## Build

```bash
cd ~/Dev/MusicRPC
make icon      # une fois : génère Resources/AppIcon.icns
make app
open build/MusicRPC.app
```

`make app` compile en release, assemble `build/MusicRPC.app` et la signe en ad-hoc.

## Premier lancement

1. L'icône ♪ apparaît dans la barre des menus.
2. Ouvre **Musique** et lance un morceau.
3. macOS demande « MusicRPC veut contrôler Musique » → **Autoriser**.
4. Va sur ton profil Discord : l'activité doit apparaître avec la pochette.

Si tu avais le plugin **AppleMusicRichPresence** de Vencord, désactive-le : sinon deux présences se battent.

## Installation

```bash
make install
```

Copie l'app dans `/Applications`. Active « Lancer au démarrage » depuis le menu ou les réglages.

## Réglages

Menu ♪ → **Réglages…**, ou `open "musicrpc://settings"` :

- ID de l'app Discord
- Pochette de l'album
- Barre de progression
- Bouton Apple Music
- Garder la présence en pause
- Intervalle de rafraîchissement (3/5/10 s)
- Lancer au démarrage
- Autoriser l'accès à Musique

## Icône Discord (optionnel)

Pour l'icône de l'app dans Discord :

1. `Resources/AppIcon-1024.png` → [portail Discord](https://discord.com/developers/applications) → ton app → **General Information** → **App Icon**.
2. Pour le petit badge sur la pochette : **Rich Presence → Art Assets** → uploader `Resources/AppIcon-512.png` avec la clé `music`. L'app envoie déjà `small_image: "music"` ; tant que l'asset n'existe pas, Discord l'ignore silencieusement.

## Dépannage

- **« Discord introuvable »** : le client Discord desktop doit tourner. L'app réessaie toutes les 10 s.
- **Aucune pochette** : l'API iTunes ne trouve pas le morceau (radio, import local, édition rare). Le reste de la présence fonctionne.
- **Accès à Musique refusé** : Réglages Système → Confidentialité et sécurité → Automatisation → MusicRPC → Musique. Après une recompilation ad-hoc, macOS peut redemander l'autorisation.
- **Journal** : menu ♪ → **Ouvrir le journal** (`~/Library/Logs/MusicRPC.log`).