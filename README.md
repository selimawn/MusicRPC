# MusicRPC

Menu bar app macOS qui affiche le morceau en cours dans **Apple Music** sur **Discord** (Rich Presence), avec pochette, photo d'artiste, liens cliquables, progression et bouton « Écouter sur Apple Music ».

> Projet personnel, non officiel, non affilié à Apple, Discord, ni à l'application « MusicRPC » du Mac App Store. Inspiré par cette dernière.

---
**English** — Native macOS menu bar app that shows the current Apple Music track as Discord Rich Presence. The UI follows the system language (French/English). Build with `make app`, open `build/MusicRPC.app`, allow Automation for Music, and use the ♪ menu for settings.

- App **Swift native**, un seul process, pas d'Electron. Empreinte mesurée : **28 Mo**.
- Lecture d'Apple Music via `osascript` (JavaScript for Automation), avec mise à jour immédiate dès que Musique change de morceau ou d'état.
- RPC Discord en direct sur le socket Unix local.
- Pochettes + photos d'artiste via l'API iTunes et la page artiste Apple Music. Discord signe les URLs externes lui-même : **aucun token ni secret**.
- Client ID Discord par défaut : `1579233188771930112` (app « MusicRPC »).
- L'activité envoie `name: "Apple Music"` → Discord affiche « Écoute Apple Music ».
- Interface **française ou anglaise** selon la langue du système (fallback anglais).
- Option : afficher le titre du morceau dans la barre des menus.

## Build

```bash
git clone https://github.com/selimawn/MusicRPC.git
cd MusicRPC
make icon      # une fois : génère les icônes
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

## Client ID Discord — ce n'est pas un secret

Le client ID (Application ID) est **public** : c'est l'identifiant de l'application Discord qui porte la Rich Presence. Il apparaît dans les URLs OAuth et dans le RPC. Ce qui est secret, c'est le **client secret** ou un **bot token** — et cette app n'en utilise aucun.

Tu peux garder l'ID par défaut ou créer ta propre application sur [discord.com/developers](https://discord.com/developers/applications), puis coller ton ID dans **Réglages → Liens & ID**. Si tu utilises l'ID par défaut, ta présence apparaîtra sous l'app « MusicRPC » avec l'icône de cette app.

## Réglages

Menu ♪ → **Réglages…**, `open "musicrpc://settings"`, ou `--settings` au lancement. Le menu affiche aussi le morceau en cours, permet de le copier et de l'ouvrir dans Apple Music.

### Général
- Activer la Rich Presence
- Type d'activité : **Écoute** / **Joue à**
- Nom affiché (format) : défaut `Apple Music`
- Détails (format) : défaut `{name}`
- État (format) : défaut `{artist} · {album}`
- Variables : `{name}` ou `{title}`, `{artist}` ou `{author}`, `{album}`, `{service}`
- Barre de progression
- Bouton « Écouter sur Apple Music »
- Garder la présence en pause
- Afficher le titre du morceau dans la barre des menus (option, désactivé par défaut)
- Intervalle 3 / 5 / 10 s
- Lancer au démarrage
- Forcer la mise à jour / Autoriser l'accès à Musique

### Images
- Grande image : pochette de l'album / photo de l'artiste / désactivée
- Texte de la grande image (format), défaut `{album}`
- Lien au clic : album / artiste / désactivé
- Petite image (badge rond) : pochette de l'album / photo de l'artiste / désactivée
- Texte de la petite image (format), défaut `{artist}`
- Lien au clic : album / artiste / désactivé
- Vider le cache des pochettes

### Liens & ID
- Lien des détails : album / artiste / désactivé (défaut album)
- Lien de l'état : album / artiste / désactivé (défaut artiste)
- Affichage dans la liste des membres : par défaut / artiste / titre
- Application ID Discord
- Portail Discord / Réinitialiser

Les liens `details_url`, `state_url`, `assets.large_url` et `assets.small_url` sont envoyés au RPC local et conservés par Discord : cliquer sur le titre, l'artiste, la pochette ou le badge ouvre la page Apple Music correspondante.

« Par défaut » dans la liste des membres n'envoie **pas** `status_display_type` (Discord garde son affichage habituel) ; « Artiste » envoie `1` et « Titre » envoie `2`.

## Notes

- En pause/arrêté, le polling ralentit à 10 s ; en lecture, il suit l'intervalle choisi. Un changement de lecture dans Musique déclenche aussi une mise à jour immédiate.
- L'icône de la barre des menus n'utilise plus d'infobulle AppKit : sur macOS 27, ces bulles peuvent rester collées à l'écran et suivre la souris. Le morceau en cours reste visible dans le menu ♪.
- Si l'artwork iTunes échoue, l'app réessaie après 30 s. « Vider le cache des pochettes » force une nouvelle récupération.
- Une deuxième instance affiche une alerte dans l'app déjà lancée ; un double-clic sur l'app ouvre les réglages.
- Le journal tourne : `MusicRPC.log`, `.log.1`, `.log.2` (512 Ko max par fichier).
- Désactiver une image envoie un clear d'activité avant la nouvelle carte, pour retirer l'ancienne image du client.
- Selon la version de Discord, les boutons d'activité peuvent ne pas apparaître dans l'onglet **Activité** de ton propre profil ; vérifie le popout membre d'un serveur. Les liens des champs et des images restent cliquables.
- Les textes de l'interface sont dans `Resources/{fr,en}.lproj` ; `InfoPlist.strings` localise aussi la demande d'automatisation Musique.
- L'option « Lancer au démarrage » utilise un LaunchAgent (pas `SMAppService`) pour rester compatible avec un build ad-hoc hors `/Applications`.

## Icône Discord (optionnel)

`Resources/AppIcon-1024.png` → [portail Discord](https://discord.com/developers/applications) → ton app → **General Information** → **App Icon**.

## Installation

```bash
make install
```

Copie l'app dans `/Applications`. Active « Lancer au démarrage » depuis le menu ou les réglages. Si tu déplaces l'app après avoir activé le lancement au démarrage, re-toggle le réglage (l'agent pointe vers le chemin de l'app).

## Dépannage

- **« Discord introuvable »** : le client Discord desktop doit tourner. L'app réessaie toutes les 10 s.
- **Aucune pochette** : l'API iTunes ne trouve pas le morceau (radio, import local, édition rare). Le reste de la présence fonctionne. Utilise « Vider le cache des pochettes ».
- **Accès à Musique refusé** : Réglages Système → Confidentialité et sécurité → Automatisation → MusicRPC → Musique. Après une recompilation ad-hoc, macOS peut redemander l'autorisation.
- **Fenêtre réglages** : redimensionnable (minimum 520×620), apparaît sur le Space courant (`.canJoinAllSpaces`), passe temporairement l'app en mode régulier (icône dans le Dock) puis revient en menu bar à la fermeture.
- **Journal** : menu ♪ → **Ouvrir le journal** (`~/Library/Logs/MusicRPC.log`).

## Sécurité

Ne commit jamais de client secret, bot token ou token Discord. Le **client ID n'est pas un secret**. Cette app ne fait aucun appel authentifié à Discord : elle se connecte uniquement au socket RPC local du client Discord.

## Licence

MIT — voir [LICENSE](LICENSE).
