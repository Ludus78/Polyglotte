#!/usr/bin/env python3
"""Polyglotte's word list (Polyglotte/Lexicon.lua): the most used words of French, English, German, Spanish and
Russian, each with its word in the four other languages, for the messages Dictionary.lua's sentences do not cover.

Sources, both free to reuse with credit (CC BY-SA, see Polyglotte/README.md):
- Wiktionary, as extracted by wiktextract (https://kaikki.org): the words, their inflected forms (a verb's
  conjugation, a Russian noun's cases) and the translation tables of the English entries;
- the subtitle word frequencies of FrequencyWords (https://github.com/hermitdave/FrequencyWords): which words are
  used, and which meaning of a word to keep (the most used).

A word of another language is read through English: the French "maison" sits in the translation table of the
English "house" next to the German "Haus". When a word has several meanings, the one whose English word is the
most used wins ("pas" is "not", not "step"). Inflected forms all read as their base word: "allons" is "go". The
result is word for word, a rough sentence, and Dictionary.lua's sentences stay first.

    python3 -I tools/polyglotte-lexicon.py <data>

<data> holds kaikki-{French,English,German,Spanish,Russian}.jsonl (https://kaikki.org/dictionary/<Language>/
kaikki.org-dictionary-<Language>.jsonl) and freq-{fr,en,de,es,ru}.txt (FrequencyWords content/2018/<l>/<l>_50k.txt).
"""
import argparse
import json
import pickle
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Lexicon.lua"
LANGS = ("en", "fr", "de", "es", "ru")  # the order of a line's fields in Lexicon.lua
NAMES = {"en": "English", "fr": "French", "de": "German", "es": "Spanish", "ru": "Russian"}
TOP = 15000  # the most used words kept, per language
VOCAB = 40000  # a word of a phrase or of a translation must be among these
SKIP_POS = {"name", "character", "symbol", "prefix", "suffix", "infix", "interfix", "circumfix", "affix",
            "punct", "abbrev", "romanization"}
SKIP_FORM_TAGS = {"table-tags", "inflection-template", "romanization", "class", "auxiliary", "error-unknown-tag",
                  "obsolete", "archaic", "dated", "rare", "nonstandard", "misspelling"}

# ---------------------------------------------------------------- Polyglotte's folding, exactly

FOLD = {}
for c in "àáâãäå":
    FOLD[c] = "a"
for c in "èéêë":
    FOLD[c] = "e"
for c in "ìíîï":
    FOLD[c] = "i"
for c in "òóôõöø":
    FOLD[c] = "o"
for c in "ùúûü":
    FOLD[c] = "u"
FOLD.update({"æ": "ae", "ç": "c", "ð": "d", "ñ": "n", "ý": "y", "ÿ": "y", "ß": "ss", "œ": "oe", "ё": "е"})
for c in list(FOLD):
    if c.upper() != c and len(c.upper()) == 1 and ord(c.upper()) < 0x100:
        FOLD[c.upper()] = FOLD[c]
FOLD["Œ"] = "oe"
FOLD["Ё"] = "е"
STRESS = dict.fromkeys(map(ord, "́̀"), None)  # Wiktionary's Russian stress marks: nobody types them


def fold_char(c):
    if "A" <= c <= "Z" or "А" <= c <= "Я":
        return c.lower()
    return FOLD.get(c, c)


def tokens(text):
    """Polyglotte's words: runs of ASCII letters and digits and of any non-ASCII character, folded."""
    text = text.translate(STRESS)
    # plain(): typographic quotes and the no-break space are ASCII separators in the game.
    for c, ascii_ in ((" ", " "), ("‘", "'"), ("’", "'"), ("‚", "'"), ("“", '"'), ("”", '"'), ("„", '"'),
                      ("«", '"'), ("»", '"'), ("¿", "?"), ("¡", "!")):
        text = text.replace(c, ascii_)
    out, cur = [], []
    for c in text:
        if c.isascii() and not c.isalnum():
            if cur:
                out.append("".join(cur))
                cur = []
        else:
            cur.append(fold_char(c))
    if cur:
        out.append("".join(cur))
    return out


def key(text):
    return " ".join(tokens(text))


def clean_word(text):
    """A word as Polyglotte writes it: one to three words of letters, no notes, no '...'."""
    text = re.sub(r"\([^)]*\)|\[[^]]*\]", "", text.translate(STRESS)).strip()
    if not text or "..." in text or "…" in text or any(c in text for c in "/=+&;:<>{}|\"") or len(text) > 30:
        return None
    if len(text.split()) > 3 or not any(ch.isalpha() for ch in text):
        return None
    return text


# ---------------------------------------------------------------- reading the sources


def ranks(data, lang):
    """Folded word -> rank (1 = most used), from the subtitle frequencies."""
    out = {}
    with open(data / f"freq-{lang}.txt", encoding="utf-8") as f:
        for line in f:
            word = line.rsplit(" ", 1)[0]
            for t in tokens(word):
                if t not in out:
                    out[t] = len(out) + 1
    return out


def rank_of(rank, text):
    """A phrase is as used as its least used word."""
    toks = tokens(text)
    if not toks:
        return 10 ** 9
    return max(rank.get(t, 10 ** 6) for t in toks)


# A gloss about the word rather than its meaning: "abbreviation of nord", "second-person singular".
GRAMMAR = re.compile(r"abbreviation|initialism|acronym|clipping|\bform\b|\bof\b.*\bof\b|-person|singular|plural|"
                     r"\bletter\b|\bname\b|\bsuffix\b|\bprefix\b")


def glosses(senses):
    """English words a sense list gives, in order: 'to go' -> 'go', 'step, pace' -> 'step', 'pace'."""
    out = []
    for s in senses:
        if s.get("form_of") or "form-of" in (s.get("tags") or []):
            continue
        for g in (s.get("glosses") or [])[:1]:
            for part in re.split(r"[;,]", re.sub(r"\([^)]*\)", "", g)):
                part = part.strip()
                part = re.sub(r"^to ", "", part)
                w = clean_word(part)
                if w and (w[0].islower() or w == "I") and not GRAMMAR.search(w):
                    out.append(w)
    return out


def read_language(data, lang, rank):
    """Folded surface form -> {base word} by its own entry (the word itself, or what it is a form of), the same
    from the inflection tables of other entries (only when the first has none: a pronoun's table lists all the
    others), base word -> English glosses, and the folded words that are names."""
    forms = defaultdict(set)
    tables = defaultdict(set)
    gloss = defaultdict(list)
    names = set()
    path = data / f"kaikki-{NAMES[lang]}.jsonl"
    with open(path, encoding="utf-8") as f:
        for line in f:
            d = json.loads(line)
            if d.get("lang_code") != lang:
                continue
            if d.get("pos") == "name":
                names.add(key(d.get("word") or ""))
            if d.get("pos") in SKIP_POS:
                continue
            word = (d.get("word") or "").translate(STRESS)
            k = key(word)
            if not k or len(k.split()) > 3 or rank_of(rank, word) > VOCAB:
                continue
            senses = d.get("senses") or []
            for s in senses:
                for fo in s.get("form_of") or []:
                    base = (fo.get("word") or "").translate(STRESS)
                    if base:
                        forms[k].add(base)
            g = glosses(senses)
            if g:
                forms[k].add(word)
                gloss[word].extend(x for x in g if x not in gloss[word])
                for fm in d.get("forms") or []:
                    tags = set(fm.get("tags") or [])
                    if tags & SKIP_FORM_TAGS:
                        continue
                    fk = key(fm.get("form") or "")
                    if fk and " " not in fk and rank_of(rank, fm["form"]) <= VOCAB:
                        tables[fk].add(word)
    for fk, bases in tables.items():
        if fk not in forms:
            forms[fk] = bases
    return forms, gloss, names


def read_english(data, rank):
    """English base word -> its translation groups: [{lang: [words]}], in the order of its senses."""
    groups = {}
    forms = defaultdict(set)
    tables = defaultdict(set)
    names = set()
    # The headword, next to its language: a line's first "word" may be one of its etymology's.
    quick = re.compile(r'"word": "((?:[^"\\]|\\.)*)", "lang": "English"')
    with open(data / "kaikki-English.jsonl", encoding="utf-8") as f:
        for line in f:
            m = quick.search(line)
            if m and rank_of(rank, json.loads('"' + m.group(1) + '"')) > VOCAB:
                continue
            d = json.loads(line)
            if d.get("lang_code") != "en":
                continue
            if d.get("pos") == "name":
                names.add(key(d.get("word") or ""))
            if d.get("pos") in SKIP_POS:
                continue
            word = d.get("word") or ""
            k = key(word)
            if not k or len(k.split()) > 3:
                continue
            senses = d.get("senses") or []
            for s in senses:
                for fo in s.get("form_of") or []:
                    if fo.get("word"):
                        forms[k].add(fo["word"])
            trans = list(d.get("translations") or [])
            for s in senses:
                trans.extend(s.get("translations") or [])
            by_sense = {}
            for t in trans:
                code = t.get("code") or t.get("lang_code")
                if code not in LANGS or code == "en":
                    continue
                w = clean_word(t.get("word") or "")
                if not w:
                    continue
                g = by_sense.setdefault(t.get("sense") or "", defaultdict(list))
                if w not in g[code]:
                    g[code].append(w)
            if by_sense:
                forms[k].add(word)
                groups.setdefault(word, []).extend(by_sense.values())
                for fm in d.get("forms") or []:
                    if set(fm.get("tags") or []) & SKIP_FORM_TAGS:
                        continue
                    fk = key(fm.get("form") or "")
                    if fk and " " not in fk:
                        tables[fk].add(word)
            elif any(not s.get("form_of") for s in senses):
                forms[k].add(word)
    for fk, bases in tables.items():
        if fk not in forms:
            forms[fk] = bases
    return groups, forms, names


# ---------------------------------------------------------------- choosing


# What a lone letter before an apostrophe stands for.
ELISION = {("en", "i"): "I", ("en", "s"): "is", ("en", "t"): "not", ("en", "ll"): "will", ("en", "re"): "are",
           ("en", "ve"): "have", ("en", "m"): "am", ("fr", "c"): "ce", ("fr", "j"): "je", ("fr", "l"): "le", ("fr", "d"): "de", ("fr", "n"): "ne",
           ("fr", "m"): "me", ("fr", "t"): "te", ("fr", "s"): "se"}


# The words the tables give badly, by hand: "-" is a word the language goes without (Russian has no articles).
ARTICLE = {"en": "a", "fr": "un", "de": "ein", "es": "un", "ru": "-"}
OVERRIDE = {("en", "a"): ARTICLE, ("en", "an"): ARTICLE, ("en", "the"): {"ru": "-"},
            ("en", "i"): {"fr": "je", "de": "ich", "es": "yo", "ru": "я"},
            ("fr", "le"): {"ru": "-"}, ("fr", "la"): {"ru": "-"}, ("fr", "les"): {"ru": "-"},
            ("fr", "un"): {"ru": "-"}, ("fr", "une"): {"ru": "-"}, ("fr", "des"): {"ru": "-"},
            ("de", "der"): {"ru": "-"}, ("de", "die"): {"ru": "-"}, ("de", "das"): {"ru": "-"},
            ("de", "den"): {"ru": "-"}, ("de", "dem"): {"ru": "-"}, ("de", "ein"): {"ru": "-"},
            ("de", "eine"): {"ru": "-"}, ("es", "el"): {"ru": "-"}, ("es", "la"): {"ru": "-"},
            ("es", "los"): {"ru": "-"}, ("es", "las"): {"ru": "-"}, ("es", "una"): {"ru": "-"}}

# The most used little words, by hand: the translation tables read them through a rarer meaning ("ich" as the
# ego, "ist" as "his", "да" as "and"). Each line: the word written in en, fr, de, es, ru; in each language, after
# the first, the forms that read as it; a form marked "=" is only written, its folded form being another word's.
CORE = [
    ("I;i", "je;j", "ich", "yo", "я"),
    ("me", "moi;me;m", "mir;mich", "me", "мне;меня;мной"),
    ("your;ur", "ton;ta;tes", "dein;deine;deinen;deinem;deiner", "tu;tus", "твой;твоя;твоё;твое;твои;твоего;твоей"),
    ("you;u;ya", "tu;toi;te;t", "du;dich;dir", "=tú;te;ti", "ты;тебя;тебе;тобой"),
    ("you", "vous", "ihr;euch", "vosotros;os;ustedes", "вы;вас;вам;вами"),
    ("he", "il", "er", "=él", "он"),
    ("him", "lui", "ihn;ihm", "le;les", "его;ему;него;нему;им"),
    ("she;her", "elle", "sie", "ella", "она;её;ее;ей;неё;нее"),
    ("we;us", "nous;on", "wir;uns", "nosotros;nos", "мы;нас;нам;нами"),
    ("they;them", "ils;elles;eux;leur", "sie", "ellos;ellas", "они;их;них;ним;ними"),
    ("my", "mon;ma;mes", "mein;meine;meinen;meinem;meiner;meins", "mi;mis", "мой;моя;моё;мое;мои;моего;моей;моих"),
    ("is;be;are;am;s;re;m", "est;être;suis;es;sommes;êtes;sont", "ist;bin;bist;sind;seid", "es;ser;soy;eres;somos;son;está;estar;estoy;estás;estamos;están",
     "-;есть;быть"),
    ("was;were", "était;étais;étaient;été", "war;waren;warst;gewesen", "era;eras;eran;fue;fui;estaba", "был;была;было;были"),
    ("have;has;had", "avoir;ai;as;avons;avez;ont;avais;avait;eu", "haben;habe;hast;hat;habt;hatte;hatten", "tengo;tener;tienes;tiene;tenemos;tienen;he;has;ha;hemos;han",
     "есть"),
    ("can;could", "peux;pouvoir;peut;pouvons;pouvez;peuvent;pourrait;pourrais", "kann;können;kannst;könnt;konnte;könnte", "puedo;poder;puedes;puede;podemos;pueden;podría",
     "можно;мочь;могу;можешь;может;можем;можете;могут"),
    ("want;wants;wanna", "veux;vouloir;veut;voulons;voulez;veulent", "will;wollen;willst;wollt;möchte", "quiero;querer;quieres;quiere;queremos;quieren",
     "хочу;хотеть;хочешь;хочет;хотим;хотите;хотят"),
    ("need;needs", "besoin", "brauche;brauchen;brauchst;braucht", "necesito;necesitar;necesitas;necesita;necesitamos",
     "нужно;нужен;нужна;нужны;надо"),
    ("know;knows;knew", "sais;savoir;sait;savons;savez;savent", "weiß;wissen;weiss;weißt;wisst", "=sé;saber;sabes;sabe;sabemos;saben",
     "знаю;знать;знаешь;знает;знаем;знаете;знают"),
    ("do;does;did;make;makes;made", "faire;fais;fait;faites;font;faisons", "machen;mache;machst;macht;tun;tue;tut", "hacer;hago;haces;hace;hacemos;hacen;hecho",
     "делать;делаю;делаешь;делает;делаем;сделать;сделай;сделаю"),
    ("go;goes;going", "aller;vais;vas;va;allons;allez;vont", "gehen;gehe;gehst;geht", "ir;voy;vas;va;vamos;van",
     "идти;иду;идёшь;идешь;идёт;идет;идём;идем;идите;пойти;пойду;пойдём;пойдем"),
    ("think;thinks;thought", "penser;pense;penses;pensez;pensons", "denken;denke;denkst;denkt;glaube;glaubst", "pensar;pienso;piensas;piensa;creo",
     "думать;думаю;думаешь;думает;думаем"),
    ("get;gets;got", "obtenir;avoir;prendre", "bekommen;kriegen;kriege;kriegst", "conseguir;consigo;obtener", "получить;взять"),
    ("-;don;doesn;didn", "-", "-", "-", "-"),
    ("-", "-;ne;n", "-", "-", "-"),
    ("not;t", "pas", "nicht", "no", "не"),
    ("to", "à", "zu;nach", "a", "к;ко"),
    ("at", "chez", "bei;beim", "=en", "у"),
    ("in", "dans", "in", "en", "в;во"),
    ("on", "sur", "auf", "sobre", "на"),
    ("with", "avec", "mit", "con", "с;со"),
    ("for", "pour", "für", "para;por", "для"),
    ("it", "ça;ca", "es", "eso;lo", "это"),
    ("this", "ce;c;ceci;cette;cet;ces", "dies;dieses;diese;dieser", "esto;este;esta;estos;estas", "этот;эта;эти;этого;этой"),
    ("what", "quoi", "was", "=qué", "что"),
    ("who", "qui", "wer", "quién;quien", "кто"),
    ("how", "comment", "wie", "=cómo", "как"),
    ("where", "où", "wo", "dónde;donde", "где"),
    ("why", "pourquoi", "warum;wieso", "por qué", "почему;зачем"),
    ("there", "=là;la bas;labas", "da;dort", "ahí;allí;allá", "там"),
    ("here", "ici", "hier", "aquí;aqui;acá", "здесь;тут"),
    ("now", "maintenant", "jetzt", "ahora", "сейчас;теперь"),
    ("so", "donc;alors", "also", "entonces;así que", "так;итак"),
    ("one", "=un", "eins", "uno", "один;одна;одно"),
    ("yes;yeah", "oui;ouais", "ja", "=sí", "да"),
    ("no", "non", "nein", "no", "нет"),
    ("all;everything", "tout;tous;toute;toutes", "alle;alles", "todo;todos;toda;todas", "все;всё;всех;весь"),
    ("well;good", "bien", "gut", "bien", "хорошо"),
    ("very", "très", "sehr", "muy", "очень"),
    ("already", "déjà", "schon", "ya", "уже"),
    ("still;again", "encore", "noch", "todavía;aún", "ещё;еще"),
    ("the", "le;la;les;l", "der;die;das;den;dem;des", "el;la;los;las", "-"),
    ("a;an", "un;une", "ein;eine;einen;einem;einer", "un;una", "-"),
    ("of the", "du;des", "vom", "del", "-"),
    ("to the", "au;aux", "zum;zur", "al", "к"),
    ("in the", "dans le", "im", "en el", "в"),
    ("-", "se;s", "sich", "se", "-;же"),
    ("would", "-", "würde;würden", "-", "бы"),
]


def core():
    """(language, folded form) -> the words of CORE's line, in LANGS order."""
    out = {}
    for row in CORE:
        written = tuple(cell.split(";")[0].lstrip("=") for cell in row)
        for lang, cell in zip(LANGS, row):
            for form in cell.split(";"):
                # "=là": written only, its folded form ("la") is another word's.
                k = key(form)
                if k and (lang, k) not in out and not form.startswith("=") and form != "-":
                    out[(lang, k)] = written
    return out


def best(words, rank):
    """The most used of some words; the first one when none is in the frequencies."""
    words = [w for w in words if w]
    if not words:
        return None
    return min(words, key=lambda w: (rank_of(rank, w), words.index(w)))


def build(data, cache):
    if cache.exists():
        with open(cache, "rb") as f:
            rank, lang_forms, lang_gloss, lang_names, en_groups, en_forms, en_names = pickle.load(f)
    else:
        rank = {l: ranks(data, l) for l in LANGS}
        lang_forms, lang_gloss, lang_names = {}, {}, {}
        for l in LANGS:
            if l == "en":
                continue
            print(f"reading {NAMES[l]}...", file=sys.stderr)
            lang_forms[l], lang_gloss[l], lang_names[l] = read_language(data, l, rank[l])
        print("reading English...", file=sys.stderr)
        en_groups, en_forms, en_names = read_english(data, rank["en"])
        with open(cache, "wb") as f:
            pickle.dump((rank, lang_forms, lang_gloss, lang_names, en_groups, en_forms, en_names), f)

    # Where each word of another language sits in the English translation tables.
    reverse = {l: defaultdict(list) for l in LANGS if l != "en"}
    for e, gs in en_groups.items():
        for gi, g in enumerate(gs):
            for l, words in g.items():
                for w in words:
                    reverse[l][w].append((e, gi))

    def targets(e, gi, src, src_word):
        """The words of every language for the English e: from its group gi, the one the source word sits in,
        else the most used of all its groups, an earlier group (a first meaning) counting more."""
        out = {"en": e}
        gs = en_groups.get(e) or []
        for l in LANGS:
            if l in ("en", src):
                continue
            pick = None
            if gi is not None:
                ws = [w for w in gs[gi].get(l, []) if rank_of(rank[l], w) <= VOCAB]
                pick = best(ws, rank[l])
            if not pick:
                scored = [(rank_of(rank[l], w) * (1 + 0.3 * i), w) for i, g in enumerate(gs) for w in g.get(l, [])
                          if rank_of(rank[l], w) <= VOCAB]
                pick = min(scored)[1] if scored else None
            out[l] = pick
        if src != "en":
            out[src] = src_word
        return out

    def english_ok(e):
        return e and "/" not in e and (e == "I" or not e.isupper()) and rank_of(rank["en"], e) <= VOCAB

    hand = core()
    lines = {}
    stats = {}
    for src in LANGS:
        names = en_names if src == "en" else lang_names[src]
        chosen = {}
        surfaces = sorted(((r, w) for w, r in rank[src].items() if r <= TOP))
        phrase_keys = []
        forms = en_forms if src == "en" else lang_forms[src]
        for fk in forms:
            if " " in fk and rank_of(rank[src], fk) <= TOP:
                phrase_keys.append(fk)
        for fk in [w for _, w in surfaces] + phrase_keys:
            bases = set(forms.get(fk) or ())
            if (src, fk) in ELISION:
                bases.add(ELISION[(src, fk)])
            # A name ("Paris") is no word to translate; a word that is also a name ("rich", "Rich") still is.
            if not bases or (fk in names and all(b[:1].isupper() for b in bases)):
                continue
            # (score, english word, group, base): the most used English word wins, the base word's own first
            # gloss counting four times, its others less, a translation table only once ("il" is "he").
            options = []
            for b in bases:
                # "IT" is not "it"; a lone letter is only its own word ("y", "в") or an elision ("j'"), and no
                # word is the plural of a letter ("is", "as").
                if (b.isupper() and len(b) > 1) or (len(fk) == 1 and key(b) != fk and ELISION.get((src, fk)) != b) \
                        or (len(key(b)) == 1 and len(fk) > 1):
                    continue
                if src == "en":
                    if b in en_groups:
                        options.append((rank_of(rank["en"], b), b, None, b))
                    continue
                gl = lang_gloss[src].get(b, [])
                tables_of = {}
                for e, gi in reverse[src].get(b, []):
                    tables_of.setdefault(e, gi)
                for e in set(gl[:4]) | set(tables_of):
                    if not english_ok(e):
                        continue
                    f = 0.15 if gl[:1] == [e] else 0.6 if e in gl[:4] else 1.0
                    if e in tables_of and e in gl:
                        f *= 0.8
                    options.append((rank_of(rank["en"], e) * f, e, tables_of.get(e), b))
            if not options:
                continue
            options.sort(key=lambda o: o[0])
            _, e, gi, b = options[0]
            t = targets(e, gi, src, b)
            t.update(OVERRIDE.get((src, fk), {}))
            chosen[fk] = tuple(t.get(l) or "" for l in LANGS)
        for (l, fk), written in hand.items():
            if l == src:
                chosen[fk] = written
        # One line per set of words, every form that reads as it before it.
        by_target = defaultdict(list)
        for fk, t in chosen.items():
            by_target[t].append(fk)
        lines[src] = by_target
        stats[src] = (len(chosen), len(by_target))
    return lines, stats


def lua(lines):
    out = [
        "-- Generated by tools/polyglotte-lexicon.py, do not edit: the most used words of each language and their",
        "-- word in the others, from Wiktionary (CC BY-SA, kaikki.org) and FrequencyWords (CC BY-SA). One line per",
        "-- meaning: its forms (folded, \";\" between them), then \"|\" and its word in en|fr|de|es|ru.",
        "local _, ns = ...",
        "ns.LEXICON = {}",
    ]
    for src in LANGS:
        body = []
        for t, fks in sorted(lines[src].items(), key=lambda kv: kv[0]):
            body.append(";".join(sorted(fks)) + "|" + "|".join(w.replace("|", " ") for w in t))
        text = "\n".join(body)
        assert "]==]" not in text
        out.append(f"ns.LEXICON.{src} = [==[\n{text}\n]==]")
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("data", type=Path)
    parser.add_argument("--rebuild", action="store_true", help="read the sources again, not the cache")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    # The parsed sources, kept between runs: named after what reading them depends on.
    cache = args.data / f"lexicon-cache-{VOCAB}-{len(SKIP_POS)}-{len(SKIP_FORM_TAGS)}.pickle"
    if args.rebuild and cache.exists():
        cache.unlink()
    lines, stats = build(args.data, cache)
    OUT.write_text(lua(lines), encoding="utf-8", newline="\n")
    for l, (forms, meanings) in stats.items():
        print(f"{l}: {forms} forms, {meanings} lines")
    print(f"{OUT.name}: {OUT.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
