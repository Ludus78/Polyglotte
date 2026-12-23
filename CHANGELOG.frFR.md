# Nouveautés

Ce que chaque version a changé, la plus récente d'abord.

## 1.6.1

- **Corrections allemand, espagnol, russe et français** :
  - **Espagnol** : suppression des `¿`/`¡` d'ouverture hors espagnol, correction de `tira dados` (*lancer les dés*), de `cómo` (ne se traduit plus par *je mange*), ajout de `se ha caído` (*déconnecté*), `pullee`, `reloguear`, `cómo llegar`, `maná` et des ailes du Monastère Écarlate.
  - **Allemand** : correction de `ich muss` (*je dois* et non *j'ai besoin d'un*), séparation de `feuer` (*feu*) et `raus aus dem feuer` (*sortez du feu*), correction de `essen` (*nourriture* vs *manger*), ajout de `ausversehen`, `porten`, `ich bin gleich wieder da`, `ich komme nicht hinterher`, `hat spaß gemacht`, `taschen sind voll` et `kurz`.
  - **Russe** : correction de `помедленнее, не успеваю хилить` (qui restait non traduit), ajout de `ждем`, `хилить`, `отходите`, `случайно`, `не беги вперед`, `дай воды`, `спасибо за пати`, et suppression des doublons sur `я пью` / `подождите секунду`.
  - **Français** : ajout de `sort` (*spell* et non *go out*), `il faut` / `je dois`, `couper` et `j'ai plus de mana`.

## 1.6.0

- **Arrêt / reprise facile (ON/OFF) et menu minimap** : ajout d'un bouton `ON` / `OFF` directement dans l'en-tête du panneau, d'une entrée sans taint dans le menu d'addons de la minimap (clic gauche : activer/arrêter, clic droit : afficher/masquer le panneau), de l'alias `/poly` et des commandes `/trad stop`, `pause`, `arret`, `start`, `resume`, `toggle`. En pause, aucune traduction ne s'affiche et le panneau ne se rouvre plus tout seul.
- **Correction de nombreuses erreurs et manques de traduction** :
  - Les entrées multi-mots du lexique sans traduction dans la langue cible sont désormais ignorées au profit du mot à mot (corrige les contractions anglaises `I don't know`, `I'm`, `isn't`, etc. qui échouaient en « trop de mots inconnus »), et un repli via l'anglais récupère des milliers de traductions manquantes entre DE/ES/RU/FR.
  - Les faux amis d'une troisième langue sont ignorés quand la langue source est identifiée (ex. le `wé` français ne bloque plus le `We` anglais, et la collision `a+` → `a` a été supprimée).
  - Nettoyage des apostrophes orphelines sur les contractions traduites mot à mot et meilleure détection de langue sur les phrases courtes.
  - Découpage des entrées trop larges du dictionnaire (`mort` vs `je suis mort`, `aide` vs `j'ai l'aggro`, `attention` vs `patrouille`, `je bois` vs `pause mana`, `quelqu'un en veut` vs `je peux need`, `partage` vs `partage la quête`, `où` vs `on est où`, `ma faute` vs `désolé`, suppression du `para` espagnol dans `Attendez`).
- **Vocabulaire WoW et chat enrichi** : ajout de plus de 80 expressions courantes (contractions EN/FR, combat, buffs, équipement/sacs/réparation, butin, LFG, ailes du Monastère Écarlate, capitales, formules sociales) dans les 5 langues + abréviations WoW neutres.
- Ajout de `## Author: Ludus` et notes TOC complètes.

## 1.5.0

- un client coréen, chinois, portugais ou italien est prévenu une fois qu'il lit l'anglais ; /trad langue et /trad couleur mettent le panneau à jour tout de suite ; un mauvais argument dit ce qui n'allait pas ; nouveaux /trad echelle et /trad reset ; les libellés longs ne sont plus coupés ; messages aussi en allemand, espagnol et russe.

