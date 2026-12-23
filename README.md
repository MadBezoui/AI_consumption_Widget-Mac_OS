# Vigie IA

Une petite barre toujours visible sur macOS qui montre où en sont vos IA (Claude, GPT/Codex, Gemini/Antigravity) et ce qu'il reste de vos quotas.

*A tiny always-on-top macOS bar showing what your AI agents are doing (Claude Code, Codex, Antigravity) and how much quota you have left. The interface is in French.*

![La barre](docs/img/barre.png)

> Toutes les captures de cette page utilisent des **données de démonstration fictives** (`--demo`).

## Ce que ça fait

- Un état par IA avec une couleur et une forme d'icône distinctes
- La liste des sessions et tâches récentes
- Les quotas en **pourcentage restant**, avec l'heure de remise à zéro
- Les jetons consommés par les agents sur le Mac, aujourd'hui et sur 7 jours
- Une barre qu'on déplace, qu'on réduit et qu'on rouvre, et un bouton pour rafraîchir
- Un menu dans la barre des menus (son de fin de tâche et lancement à l'ouverture de session, désactivés par défaut)

| Couleur | État |
|---|---|
| Bleu | en cours |
| Orange | vous attend |
| Vert | terminé depuis moins de 30 minutes |
| Rouge | erreur (détectée pour Claude uniquement) |
| Gris | inactif |

| Claude | GPT |
|---|---|
| ![Détail Claude](docs/img/claude.png) | ![Détail GPT](docs/img/gpt.png) |
| **Gemini** | **Comptes liés** |
| ![Détail Gemini](docs/img/gemini.png) | ![Configuration](docs/img/comptes.png) |

Une fois réduite, la barre ne garde que les états.

![Barre réduite](docs/img/reduite.png)

## Installation

Il faut macOS 14 ou plus récent et les outils de développement d'Apple (`xcode-select --install`).

```bash
git clone https://github.com/MadBezoui/AI_consumption_Widget-Mac_OS.git
cd AI_consumption_Widget-Mac_OS
sh build.sh
```

Le script compile l'application, l'installe dans `~/Applications/Vigie IA.app` et la lance. Il n'y a aucune dépendance à télécharger pour la compilation.

Pour afficher le quota Claude, il faut aussi l'outil `zstd` (`brew install zstd`).

Pour essayer l'interface sans lire vos fichiers :

```bash
./build/VigieIA --demo
```

## D'où viennent les chiffres

| IA | Source | Ce qui n'est pas suivi |
|---|---|---|
| Claude | journaux de Claude Code dans `~/.claude`, sessions de l'application Claude, et la copie en cache de sa page d'utilisation pour le quota | conversations du chat claude.ai |
| GPT | journaux de Codex dans `~/.codex`. Quotas via `codex app-server` si vous liez le compte | conversations du chat ChatGPT |
| Gemini | base locale d'Antigravity dans `~/.gemini`. Quotas via `agy usage` si vous liez le compte | Gemini sur le web et sur mobile |

Le quota affiché est un relevé. Son heure est indiquée sous les jauges.

## Vie privée

- L'application n'envoie rien elle-même et ne contient aucune télémétrie.
- Elle lit en lecture seule des titres de sessions, des noms de dossiers, des compteurs et des pourcentages. Les journaux sont parcourus pour compter les jetons.
- Elle ne lit ni mot de passe, ni cookie, ni jeton d'accès.
- La liaison des comptes est facultative. Elle passe par les outils officiels (`codex`, `agy`), qui interrogent alors OpenAI ou Google environ toutes les cinq minutes.

## Limites

- Les formats lus sur le disque ne sont pas documentés. Une mise à jour de Claude, Codex ou Antigravity peut casser une partie de l'affichage. Le quota Claude est le plus fragile.
- Testé sur un seul Mac. Les états « vous attend », et « en cours » pour Codex et Antigravity, n'ont pas été vérifiés en conditions réelles.
- L'état des conversations dans le navigateur n'est pas accessible.

Ce projet n'est affilié ni à Anthropic, ni à OpenAI, ni à Google.

## Auteur et licence

Madani Bezoui. Licence [MIT](LICENSE).
