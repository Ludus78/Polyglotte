#!/usr/bin/env python3
"""The words Polyglotte's dictionary should learn next: what players wrote in their group's chat that it did not
know, as Petit Œil noted it (kind `mo`, PetitOeil/FORMAT.md) and wowaddons.gg merged it (`oeil_mots.json`, one of
the exports of site/src/oeil of the wowaddons repository).

Only the words seen on 3 devices or more come out: one player's typo, or a name that slipped through, stays
behind. The words the dictionary already holds are left out, so the list shrinks as Dictionary.lua grows.

    python3 -I tools/polyglotte-words.py <export>/oeil_mots.json              # every language, 50 each
    python3 -I tools/polyglotte-words.py <export>/oeil_mots.json --lang ru --top 200
"""
import argparse
import json
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path

DICTIONARY = Path(__file__).resolve().parent.parent / "Dictionary.lua"
LANGS = ("fr", "en", "de", "es", "ru")
DEVICES = 3


def fold(text):
    """Polyglotte's folding, near enough: lowercase, no accents, ё as е, words joined by one space."""
    text = text.lower().replace("ё", "е").replace("ß", "ss").replace("œ", "oe").replace("æ", "ae")
    text = "".join(c for c in unicodedata.normalize("NFD", text) if unicodedata.category(c) != "Mn" or c == "̆")
    text = unicodedata.normalize("NFC", text)
    return " ".join(re.findall(r"\w+", text))


def known():
    """Every form of the dictionary, folded, and every word inside one."""
    forms = set()
    for _, value in re.findall(r'\b(fr|en|de|es|ru|all) = "([^"]*)"', DICTIONARY.read_text(encoding="utf-8")):
        for form in value.split(";"):
            key = fold(form)
            if key:
                forms.add(key)
    return forms


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("export", type=Path, help="oeil_mots.json")
    parser.add_argument("--lang", choices=LANGS)
    parser.add_argument("--top", type=int, default=50)
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    rows = json.loads(args.export.read_text(encoding="utf-8"))
    forms = known()
    # One line per word and language, whatever the reader's game language was.
    words = defaultdict(lambda: {"obs": 0, "devices": 0})
    for row in rows:
        lang, word = row.get("lang"), row.get("word")
        if lang not in LANGS or not isinstance(word, str) or (args.lang and lang != args.lang):
            continue
        w = words[(lang, word)]
        w["obs"] += int(row.get("obs") or 0)
        # A device may have read the word in two game languages: the most a row says is a floor, not a sum.
        w["devices"] = max(w["devices"], int(row.get("devices") or 0))
    by_lang = defaultdict(list)
    for (lang, word), w in words.items():
        if w["devices"] >= DEVICES and fold(word) not in forms:
            by_lang[lang].append((w["devices"], w["obs"], word))
    if not by_lang:
        print(f"no word seen on {DEVICES} devices or more that the dictionary lacks", file=sys.stderr)
    for lang in LANGS:
        for devices, obs, word in sorted(by_lang[lang], reverse=True)[: args.top]:
            print(f"{lang}\t{word}\t{devices}\t{obs}")


if __name__ == "__main__":
    main()
