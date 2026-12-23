# Changelog

What each version changed, newest first.

## 1.6.1

- **German, Spanish, Russian and French fixes**:
  - Spanish: stripped opening `¿`/`¡` when translating to other languages, fixed `tira dados` (roll) and `cómo` (no longer read as `eat`), added `se ha caído` (disconnected), `pullee`, `reloguear`, `cómo llegar`, `maná`, and Scarlet Monastery wing combinations.
  - German: fixed `ich muss` (`I have to` instead of `I need a`), separated `feuer` (fire noun) from `raus aus dem feuer` (move out of fire), fixed `essen` (food vs eat), added `ausversehen`, `porten`, `ich bin gleich wieder da`, `ich komme nicht hinterher`, `hat spaß gemacht`, `taschen sind voll`, and `kurz`.
  - Russian: fixed `помедленнее, не успеваю хилить` (was untranslated), added `ждем`, `хилить`, `отходите`, `случайно`, `не беги вперед`, `дай воды`, `спасибо за пати`, and fixed doubled `я пью` / `подождите секунду`.
  - French: added `sort` (`spell` instead of `go out`), `il faut` / `je dois`, `couper`, and `j'ai plus de mana`.

## 1.6.0

- **Easy ON/OFF pause & minimap addon menu**: added a prominent green `ON` / red `OFF` button in the panel header, taint-free minimap addon menu callbacks (Left-click toggles ON/OFF, Right-click toggles the panel), `/poly` alias, and `/trad stop`, `pause`, `start`, `resume`, `toggle`. Pausing stops all translations and keeps the panel from auto-opening until resumed.
- **Major translation accuracy fixes**:
  - Skipped multi-word Wiktionary entries with empty target slots (fixing thousands of English contractions like `I don't know`, `I'm`, `isn't` that previously aborted as untranslated) and added English-pivot fallback across `Lexicon.lua` languages.
  - Ignored single-word third-language false friends when the source language is detected (e.g. French `wé` no longer hijacks English `We`, and removed accidental `a+` → `a` collision).
  - Cleaned stray apostrophe separators on word-by-word contraction translations and improved short-sentence language detection.
  - Split over-broad dictionary entries (`dead` vs `I'm dead`, `help` vs `I have aggro`, `watch out` vs `patrol`, `drinking` vs `Mana break`, `anyone need` vs `can I need`, `share` vs `share the quest`, `where` vs `where are you`, `my bad` vs `sorry`, removed Spanish `para` from `wait`).
- **Expanded WoW & everyday chat vocabulary**: added 80+ high-frequency contraction, combat, buff, gear/bags/repair, loot, LFG, Scarlet Monastery wing, capital city, and social expressions in all 5 languages (`en`, `fr`, `de`, `es`, `ru`) plus neutral WoW abbreviations.
- Unified `## Author: Ludus` and localized TOC notes.

## 1.5.0

- a Korean, Chinese, Portuguese or Italian client is told once that it reads English; /trad lang and /trad color update the panel at once; a wrong argument says what was wrong; new /trad scale and /trad reset; long button labels no longer cut; messages in German, Spanish and Russian too.

## 1.4.2

- `/trad panel` shows the panel at the first try when it was on but hidden out of a group, instead of turning it off.

## 1.4.1

- untranslated lines said, negations kept, sent phrases echoed

## 1.4.0

- everything else word for word, from Wiktionary

## 1.3.0

- the words the dictionary should learn

## 1.2.1

- more of a Russian group's chat

## 1.2.0

- the way to a dungeon in Russian, little words, "à" kept whole

## 1.1.0

- never your own lines, the panel speaks English, no half translations

## 1.0.1

- the panel sends through C_ChatInfo where the client has it, and no ## Author
