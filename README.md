[![Install on WowAddons.gg](https://wowaddons.gg/ludus/Polyglotte/badge.svg)](https://wowaddons.gg/ludus/Polyglotte)

Polyglotte translates your dungeon group's chat into your language. When a player writes in French, English, German, Spanish or Russian, the words it knows show again under the message, in turquoise, in yours. It works offline, from its own dictionary.

## What it translates

- The group, raid and instance chat, whispers, the group-finding channel, and /say or /yell inside a dungeon.
- Dungeon calls and slang: pull, wait for mana, kick, CC, "ta pull toute l'armée", "esperad", "жду ману"...
- Classes, roles, loot words, and every WoW Forever dungeon's name and nickname (SFK, BRD, Mortemines, Todesminen...).
- The way to a dungeon: zones and cities (the Barrens, Booty Bay, Orgrimmar), portals, flying, "no summons", "how do we get there".
- Everything else, word for word: the 15,000 most used words of each language and their forms (a verb's conjugation, a Russian noun's cases). The result is rough ("vie est précieux" for "Life is precious"), but you get the gist. The dungeon sentences above always come first.
- With Petit Œil installed, the words it does not know yet in your group's chat go to Petit Œil, one by one, never the sentence, who wrote it, a whisper nor a name. WowAddons sends them only if you ticked its box, so the dictionary can learn the words players really write.
- Only what it understands: a sentence whose words it mostly does not know stays as it was written, rather than half translated. A name inside a sentence (a player's) stays as it is. What you write yourself is never translated.

## The panel & quick ON/OFF

- It shows by default in a group or a dungeon, with the usual calls: Ready?, Wait!, Mana break, Pulling, Interrupt!, Crowd control!, Thanks...
- Its buttons are in your language; a click sends the sentence in English, the language the whole group reads, and your chat says what was sent ("Sent: Mana break"), for you only.
- Click the green **ON** / red **OFF** button in the panel header (or **Left-click** Polyglotte in the minimap addon menu) to stop or resume translations at any time. **Right-click** the minimap menu entry to show or hide the panel.
- Its X hides it; `/trad panel` brings it back. Drag it where you like.

## Commands

- `/trad` (or `/poly`) the options; `/trad on`, `off`, `stop`, `pause`, `start`, `resume`, or `toggle`.
- `/trad lang fr` (en, de, es, ru, auto) the language you read.
- `/trad color 2ee6d6` the colour of the translations.
- `/trad scale 0.8` the panel size (0.6 to 1.5); `/trad reset` puts its size and place back.
- `/trad untranslated` on by default: a line in another language that could not be translated shows a short grey line saying so ("(not translated: too many unknown words)"); lines in your language stay silent.
- `/trad test <text>` what Polyglotte shows for a text.

## Sources

The word list (`Lexicon.lua`, made by `tools/polyglotte-lexicon.py`) comes from [Wiktionary](https://en.wiktionary.org), as extracted by [kaikki.org](https://kaikki.org), and the word frequencies of [FrequencyWords](https://github.com/hermitdave/FrequencyWords), both under [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/): `Lexicon.lua` is under that licence too.
