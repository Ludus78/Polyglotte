[![Installer sur WowAddons.gg](https://wowaddons.gg/ludus/Polyglotte/badge.svg)](https://wowaddons.gg/ludus/Polyglotte)

Polyglotte traduit le chat de ton groupe de donjon dans ta langue. Quand un joueur écrit en français, anglais, allemand, espagnol ou russe, les mots qu'il connaît s'affichent de nouveau sous le message, en turquoise, dans la tienne. Il marche sans internet, avec son propre dictionnaire.

## Ce qu'il traduit

- Le chat de groupe, de raid et d'instance, les chuchotements, le canal de recherche de groupe, et /dire ou /crier dans un donjon.
- Les annonces et l'argot de donjon : pull, pause mana, kick, CC, « ta pull toute l'armée », « esperad », « жду ману »...
- Les classes, les rôles, le vocabulaire du butin, et le nom et le surnom de chaque donjon de WoW Forever (SFK, BRD, Deadmines, Todesminen...).
- Le chemin vers un donjon : zones et villes (les Tarides, Baie-du-Butin, Orgrimmar), portails, vol, « pas d'invocation », « comment on y va ».
- Tout le reste, mot à mot : les 15 000 mots les plus utilisés de chaque langue et leurs formes (la conjugaison d'un verbe, les cas d'un nom russe). Le résultat est approximatif (« life is precious » donne « vie est précieux »), mais on comprend l'idée. Les phrases de donjon ci-dessus passent toujours en premier.
- Avec Petit Œil installé, les mots qu'il ne connaît pas encore dans le chat de ton groupe vont à Petit Œil, un par un, jamais la phrase, ni qui l'a écrite, ni un chuchotement, ni un nom. WowAddons ne les envoie que si tu as coché sa case : le dictionnaire apprend ainsi les mots que les joueurs écrivent vraiment.
- Seulement ce qu'il comprend : une phrase dont il ne connaît pas la plupart des mots reste telle qu'elle a été écrite, plutôt qu'à moitié traduite. Un nom dans une phrase (celui d'un joueur) reste tel quel. Ce que tu écris toi-même n'est jamais traduit.

## Le panneau et l'arrêt rapide (ON/OFF)

- Il s'affiche par défaut en groupe ou en donjon, avec les phrases habituelles : Prêts ?, Attendez !, Pause mana, Je pull, Kick !, Contrôlez !, Merci...
- Ses boutons sont dans ta langue ; un clic envoie la phrase en anglais, la langue que tout le groupe lit, et ton chat dit ce qui a été envoyé (« Envoyé : Mana break »), pour toi seul.
- Clique sur le bouton **ON** / **OFF** en haut du panneau (ou **clic gauche** sur Polyglotte dans le menu d'addons de la minimap) pour arrêter ou reprendre la traduction à tout moment. **Clic droit** dans le menu de la minimap affiche ou masque le panneau.
- Son X le cache ; `/trad panneau` le rouvre. Déplace-le où tu veux.

## Commandes

- `/trad` (ou `/poly`) les options ; `/trad on`, `off`, `stop`, `pause`, `arret`, `start`, `resume` ou `toggle`.
- `/trad langue fr` (en, de, es, ru, auto) la langue que tu lis.
- `/trad couleur 2ee6d6` la couleur des traductions.
- `/trad echelle 0,8` la taille du panneau (0,6 à 1,5) ; `/trad reset` remet sa taille et sa place.
- `/trad nontraduit` activé par défaut : une ligne dans une autre langue qui n'a pas pu être traduite affiche une courte ligne grise qui le dit (« (non traduit : trop de mots inconnus) ») ; les lignes dans ta langue restent silencieuses.
- `/trad test <texte>` ce que Polyglotte affiche pour un texte.

## Sources

La liste de mots (`Lexicon.lua`, faite par `tools/polyglotte-lexicon.py`) vient du [Wiktionnaire](https://en.wiktionary.org), extrait par [kaikki.org](https://kaikki.org), et des fréquences de mots de [FrequencyWords](https://github.com/hermitdave/FrequencyWords), tous deux sous licence [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/) : `Lexicon.lua` est sous cette licence aussi.
