"""Polyglotte out of the game: its Lua runs in a real Lua 5.1 (lupa) against a stand-in of the WoW API.

    python site/addons/tests/polyglotte_test.py
"""
import os
import unittest

from lupa import lua51

ADDON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

API = r"""
W = { locale = "frFR", printed = {}, sent = {}, filters = {}, timers = {}, group = {}, raid = false,
      instance = false, player = "Moi", guid = "Player-1-0001", frames = {} }
local Wd = W
function GetLocale() return Wd.locale end
function print(s) Wd.printed[#Wd.printed + 1] = s end
function UnitName(unit)
  if unit == "player" then return Wd.player end
  local n = unit:match("%d+")
  return Wd.group[tonumber(n)]
end
function UnitGUID(unit) if unit == "player" then return Wd.guid end end
function UnitExists(unit) return unit == "player" or UnitName(unit) ~= nil end
function Ambiguate(name) return (name:gsub("%-.*$", "")) end
function IsInGroup() return #Wd.group > 0 end
function IsInRaid() return Wd.raid end
function GetNumGroupMembers() return #Wd.group > 0 and #Wd.group + 1 or 0 end
function IsInInstance() return Wd.instance end
function SendChatMessage(msg, channel) Wd.sent[#Wd.sent + 1] = { msg = msg, channel = channel } end
C_ChatInfo = {}
C_Timer = { After = function(d, f) Wd.timers[#Wd.timers + 1] = f end }
function run() local t = Wd.timers; Wd.timers = {}; for _, f in ipairs(t) do f() end end
function ChatFrame_AddMessageEventFilter(event, f) Wd.filters[event] = f end
-- Any frame: every method is a no-op, but a few remember what they are told.
local function frame(name)
  local f = { scripts = {}, shown = true, lines = {} }
  setmetatable(f, { __index = function(t, k)
    return function(self, ...)
      if k == "SetScript" then local what, fn = ...; self.scripts[what] = fn
      elseif k == "Show" then self.shown = true
      elseif k == "Hide" then self.shown = false
      elseif k == "IsShown" then return self.shown
      elseif k == "AddMessage" then self.lines[#self.lines + 1] = (...)
      elseif k == "SetText" then self.text = (...)
      elseif k == "SetScale" then self.scale = (...)
      elseif k == "SetSize" then self.size_w = (...)
      elseif k == "CreateFontString" or k == "GetFontString" then return frame()
      end
    end
  end })
  if name then _G[name] = f end
  Wd.frames[#Wd.frames + 1] = f
  return f
end
function CreateFrame(kind, name) return frame(name) end
UIParent = frame()
SlashCmdList = {}
function fire(event, ...)
  for _, f in ipairs(Wd.frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
-- A message as the chat frame sees it: (frame, event, text, author, lang, channel, author2, flags, zone, index, base, _, lineID, guid)
local nextLine = 0
function chat(event, text, author, base, guid)
  nextLine = nextLine + 1
  local cf = frame()
  Wd.filters[event](cf, event, text, author, "", "", "", "", 0, 0, base, nil, nextLine, guid or "Player-1-0042")
  run()
  return cf.lines[1]
end
"""


def load(locale="frFR"):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(API)
    lua.globals().W.locale = locale
    ns = lua.table()
    for name in ("Dictionary.lua", "Lexicon.lua", "Polyglotte.lua"):
        with open(os.path.join(ADDON, name), encoding="utf-8") as f:
            chunk = lua.eval("function(src, name) return assert(loadstring(src, name)) end")(f.read(), name)
        chunk("Polyglotte", ns)
    lua.globals().fire("ADDON_LOADED", "Polyglotte")
    return lua, ns


def translate(ns, text, to):
    out = ns.translate(text, to)
    return out[0] if isinstance(out, tuple) else out


class Translate(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lua, cls.ns = load()

    def t(self, text, to):
        return translate(self.ns, text, to)

    def test_slang_to_english(self):
        out = self.t("Ouech le couz va si pas trop fort, ta pull toute l'armée", "en")
        self.assertIn("hi", out)
        self.assertIn("mate", out)
        self.assertIn("slow down", out)
        self.assertIn("you pulled everything", out)

    def test_english_to_french(self):
        self.assertEqual(self.t("wait mana pls", "fr"), "Pause mana s'il vous plaît")
        self.assertEqual(self.t("everyone ready?", "fr"), "Prêts?")
        # "ready" is French players' own word too.
        self.assertIsNone(self.t("ready?", "fr"))

    def test_own_language_is_left_alone(self):
        self.assertIsNone(self.t("attendez le mana svp", "fr"))
        self.assertIsNone(self.t("go sfk ?", "fr"))
        self.assertIsNone(self.t("tank heal dps", "de"))

    def test_common_words_are_not_translated(self):
        # A French "si" or "ne" is no Spanish yes, no German no: the line is French, its words read as French.
        out = self.t("je ne sais pas si", "en")
        self.assertIn("if", out.split())
        self.assertNotIn("yes", out)
        self.assertIsNone(self.t("los mobs", "es"))

    def test_german_and_russian(self):
        self.assertIn("Pause mana", self.t("Manapause bitte", "fr"))
        self.assertIn("pause mana", self.t("жду ману", "fr").lower())
        self.assertIn("Manapause", self.t("need mana", "de"))

    def test_capitals_and_accents_do_not_count(self):
        self.assertEqual(self.t("ESPERAD", "fr"), "Attendez")
        self.assertEqual(self.t("ЖДИТЕ", "fr"), "Attendez")

    def test_dungeon_names(self):
        self.assertEqual(self.t("suche heiler für Todesminen", "fr").split()[-1], "Mortemines")
        self.assertIn("Donjon d'Ombrecroc", self.t("lfm shadowfang keep", "fr"))
        self.assertIn("Deadmines", self.t("lfm heal mortemines", "en"))

    def test_markup_is_read_as_text(self):
        out = self.t("|cffff0000wait|r for mana |Hitem:123|h[Sword of the Wind]|h", "fr")
        self.assertTrue(out.startswith("Pause mana"))
        self.assertIn("[Sword of the Wind]", out)
        self.assertNotIn("|", out)

    def test_a_word_reads_as_that_word(self):
        # "thanks" is "Merci", not the panel's whole sentence; "there" is not "here".
        self.assertEqual(self.t("thanks", "fr"), "Merci")
        self.assertEqual(self.t("over there", "fr"), "là-bas")
        self.assertEqual(self.t("omw", "fr"), "J'arrive")
        self.assertEqual(self.t("for a quest", "fr"), "pour une quête")
        self.assertEqual(self.t("can u guys share all quests?", "fr"), "Partagez toutes les quêtes?")

    def test_a_sentence_the_word_list_knows(self):
        # Seen in a dungeon: the sentences of Dictionary.lua do not cover them, the word list (Lexicon.lua) does,
        # word for word.
        self.assertIn("perle", self.t("there is a pearl u can collect", "fr"))
        self.assertIn("quête", self.t("That it, two are inside dungeon, one is a quest chain", "fr"))
        self.assertEqual(self.t("underwater passage to the right", "fr"), "sous l'eau passage à droite")
        self.assertEqual(self.t("Life is precious", "fr"), "vie est précieux")
        self.assertEqual(self.t("где мой меч", "fr"), "où mon épée")
        self.assertEqual(self.t("ich habe keine Zeit", "en"), "I have no time")
        # The reader's own language is still left alone, whatever the word list holds.
        self.assertIsNone(self.t("je vais à la maison", "fr"))
        # A capital inside a sentence is a name: a player's is kept as it is.
        self.assertEqual(self.t("give it to Thorgar", "fr").split()[-1], "Thorgar")
        # Russian goes without articles.
        self.assertEqual(self.t("a pearl", "ru"), "перл")
        # A capital after the end of a sentence, or in a shouted line, is no name.
        self.assertIn("où est", self.t("ok. Where is the pearl?", "fr"))
        self.assertIn("perle", self.t("I NEED A PEARL", "fr"))
        # A link's words stay as they are, even next to the word list's words.
        self.assertEqual(self.t("take the [Pearl of the Deeps] now", "fr"), "prends le [Pearl of the Deeps] maintenant")

    def test_negated_calls_keep_their_negation(self):
        # "don't pull" read word for word was "pull", "arrêtez pas" was "stop dps": the call flipped.
        cases = [
            ("don't pull", "fr", "Ne pullez pas"), ("do not pull", "de", "Nicht pullen"),
            ("dont wait", "es", "No esperéis"), ("don't stop", "ru", "Не останавливайтесь"),
            ("ne pull pas", "en", "Don't pull"), ("pull pas", "de", "Nicht pullen"),
            ("n'attendez pas", "en", "Don't wait"), ("arrêtez pas", "en", "Don't stop"),
            ("ne stoppez pas", "de", "Nicht aufhören"),
            ("nicht pullen", "en", "Don't pull"), ("wartet nicht", "fr", "N'attendez pas"),
            ("hört nicht auf", "en", "Don't stop"),
            ("no pulleéis", "fr", "Ne pullez pas"), ("no esperes", "en", "Don't wait"), ("no paréis", "de", "Nicht aufhören"),
            ("не пулите", "fr", "Ne pullez pas"), ("не ждите", "en", "Don't wait"),
            ("не останавливайтесь", "en", "Don't stop"),
        ]
        for text, to, want in cases:
            self.assertEqual(self.t(text, to), want, f"{text} -> {to}")
        # In a sentence, the rest still reads word for word.
        self.assertTrue(self.t("don't pull yet", "fr").startswith("Ne pullez pas"))
        # The calls themselves are unchanged, and the reader's own negation is left alone.
        self.assertEqual(self.t("wait", "fr"), "Attendez")
        self.assertIsNone(self.t("ne pull pas", "fr"))
        self.assertIsNone(self.t("don't pull", "en"))

    def test_a_half_known_sentence_is_left_alone(self):
        # Words neither the sentences nor the word list know: half translated helps no one.
        self.assertIsNone(self.t("zorglub blorf quest", "fr"))

    def test_russian_group_on_the_way_to_gnomeregan(self):
        # Seen in a group on the way to Gnomeregan.
        self.assertEqual(self.t("а потом в гномерган", "fr"), "et après Gnomeregan")
        self.assertEqual(self.t("можно со степей", "fr"), "on peut depuis les Tarides")
        self.assertEqual(self.t("Летим к месту... призывов нет", "fr"), "on y va en vol... pas d'invocation")
        self.assertEqual(self.t("откуда норм добираться ?", "fr"), "comment on y va ?")
        self.assertEqual(self.t("зачем лететь через пиратскую бухту", "fr"), "pourquoi voler en passant par Baie-du-Butin")
        self.assertEqual(self.t("и в пиратскую бухту в портал", "fr"), "et Baie-du-Butin portail")
        self.assertEqual(self.t("понял ?", "fr"), "compris ?")
        self.assertIn("Orgrimmar", self.t("квест в оргри возьми", "en"))
        self.assertEqual(self.t("теперь ногами к вам?", "fr"), "maintenant à pied vers vous?")
        self.assertEqual(self.t("в подгород, а потом в ясень?", "fr"), "Fossoyeuse, et après Orneval?")
        self.assertEqual(self.t("или порт ты говорил", "fr"), "ou bien portail tu as dit")
        self.assertEqual(self.t("flying too", "fr"), "voler aussi")
        self.assertEqual(self.t("кв сдай", "fr"), "quête rends")
        self.assertEqual(self.t("кому сдать?", "fr"), "on la rend à qui?")
        self.assertEqual(self.t("нет никого тут", "fr"), "il y a personne ici")
        self.assertEqual(self.t("я в лагере громгол", "fr"), "je suis à Campement Grom'gol")
        self.assertEqual(self.t("все", "fr"), "c'est bon")
        self.assertEqual(self.t("я думаю и без танка пройдем? должен прохилить", "fr"),
                         "je crois sans tank ça passe? devrait tenir au heal")
        self.assertEqual(self.t("я тут не был так чт охз", "fr"), "première fois donc aucune idée")
        self.assertEqual(self.t("че думаете", "fr"), "vous en pensez quoi")
        self.assertEqual(self.t("who is leed", "fr"), "qui est le chef")
        self.assertEqual(self.t("го в иглошкурых", "fr"), "on y va Kraal de Tranchebauge")
        self.assertIn("j'y vais pas", self.t("я в иглошкурых не пойду, мне гномреган нужен для ачивы", "fr"))
        self.assertIn("pour le haut fait", self.t("я в иглошкурых не пойду, мне гномреган нужен для ачивы", "fr"))
        self.assertEqual(self.t("мы можем так трайнуть", "fr"), "on peut donc tenter")
        self.assertEqual(self.t("prist дай поиск", "fr"), "prist lance la recherche")
        self.assertEqual(self.t("брал всё вроде", "fr"), "j'ai tout pris je crois")
        self.assertIn("téléporteur je vois pas", self.t("где телепорт не вижу", "fr"))
        # A word common to two languages is still no other language's word: "y" is not Spanish "and".
        self.assertEqual(self.t("il y a", "en"), "there is")
        self.assertNotIn("and", self.t("il y a", "en"))
        # A language's own little words alone are not ideas: no "non" for every Russian "не", no "via" for "par".
        self.assertNotIn("non", self.t("я не был в гномере, все норм?", "fr") or "")
        self.assertEqual(self.t("par contre", "en"), "on the contrary")

    def test_unknown_words_for_the_dictionary(self):
        lua = self.lua
        def words(msg, to="fr", skip=None):
            out = self.ns.unknownWords(msg, to, lua.table_from({w: True for w in (skip or [])}))
            if out is None or out[0] is None:
                return None
            return out[0], sorted(out[1].values())
        # Each word once, alone and in no order: the line cannot be put back together.
        # "так" is in the word list: only the words neither knows.
        self.assertEqual(words("мы можем так зюзюка так кукарямба"), ("ru", ["зюзюка", "кукарямба"]))
        # A capitalised word, even first or accented, may be a name; the writer and the group are left out by name.
        self.assertEqual(words("я в Лвагере громгол"), None)
        self.assertEqual(words("Зюзюка кукарямба"), ("ru", ["кукарямба"]))
        self.assertEqual(words("wait for mana and tank pulls Élodie"), None)
        self.assertEqual(words("privet зюзюка", skip=["privet"]), ("ru", ["зюзюка"]))
        # The reader's own language, or a line whose language cannot be told, gives nothing.
        self.assertIsNone(words("мы можем так зюзюка", "ru"))
        self.assertIsNone(words("blorp zingle"))
        self.assertEqual(words("wait for mana and tank pulls zingle"), ("en", ["zingle"]))
        # Links, numbers and anything else than letters stay out.
        self.assertEqual(words("зюзюка [Меч ветра] 25 :)"), ("ru", ["зюзюка"]))

    def test_every_entry_says_each_language(self):
        missing = []
        for entry in self.ns.WORDS.values():
            for lang in ("fr", "en", "de", "es", "ru"):
                if not entry.say[lang]:
                    missing.append(f"{entry.id}:{lang}")
        self.assertEqual(missing, [])

    def test_contractions_and_false_friend_fixes(self):
        # English contractions no longer drop negations or abort as unknown.
        self.assertEqual(self.t("I don't know", "fr"), "je ne sais pas")
        self.assertEqual(self.t("I can't heal you, you're out of range", "fr"),
                         "je ne peux pas soigner tu, tu es hors de portée")
        self.assertEqual(self.t("he isn't here", "fr"), "il n'est pas ici")
        self.assertEqual(self.t("doesn't work", "fr"), "ça ne marche pas")
        self.assertEqual(self.t("don't die", "fr"), "ne meurs pas")
        self.assertEqual(self.t("don't stand in the fire", "fr"), "ne restez pas dans le feu")
        self.assertTrue(self.t("We didn't wipe, nice job!", "fr").startswith("nous n'a pas"))
        # French contractions to English.
        self.assertEqual(self.t("c'est pas grave, j'arrive", "en"), "no problem, on my way")
        self.assertEqual(self.t("t'es prêt ? on y va", "en"), "you're ready ? let's go")
        self.assertEqual(self.t("y'a une patrouille derrière", "en"), "there is a patrol behind")
        # Fixed false friends & over-broad dictionary entries.
        self.assertEqual(self.t("boss is dead", "fr"), "boss est mort")
        self.assertTrue(self.t("help me with this quest please", "fr").startswith("aide-moi"))
        self.assertNotIn("patrouille", self.t("watch out for the boss", "fr").lower())
        self.assertNotIn("patrouille", self.t("cuidado con el boss", "fr").lower())
        self.assertNotIn("patrouille", self.t("pass auf, der boss kommt", "fr").lower())
        self.assertEqual(self.t("espera para el boss", "fr"), "Attendez pour le boss")
        self.assertEqual(self.t("can someone share the quest?", "fr"), "partage la quête?")
        self.assertEqual(self.t("I need a portal to Orgrimmar", "fr"), "j'ai besoin d'un portail à Orgrimmar")
        self.assertIn("sacs pleins", self.t("bags are full, need to repair", "fr"))
        self.assertIn("équipement", self.t("I have to repair my gear", "fr"))
        self.assertIn("lancer les dés", self.t("roll for need or greed", "fr"))
        self.assertIn("cupidité", self.t("roll for need or greed", "fr"))

    def test_wow_vocabulary_and_abbreviations(self):
        self.assertEqual(self.t("brb bio", "fr"), "pause toilettes")
        self.assertIn("félicitations", self.t("gz on the loot!", "fr").lower())
        self.assertIn("bonne chance et bon jeu", self.t("gl hf everyone", "fr"))
        self.assertIn("Cathédrale", self.t("LF1M tank and heal for SM Cath", "fr"))
        self.assertIn("1 de plus", self.t("we need 1 more dps", "fr"))
        self.assertIn("revenir au corps", self.t("run back after wipe", "fr"))
        self.assertIn("intelligence", self.t("buff int and fort pls", "fr"))
        self.assertIn("endurance", self.t("buff int and fort pls", "fr"))
        self.assertIn("ça lag", self.t("sry my bad, lagging", "fr"))

    def test_german_spanish_russian_and_french_fixes(self):
        # German -> French
        self.assertEqual(self.t("ich muss kurz reparieren, taschen sind voll", "fr"),
                         "je dois vite fait réparer, sacs pleins")
        self.assertEqual(self.t("geh nicht ins feuer!", "fr"), "aller pas dans le feu!")
        self.assertIn("nourriture", self.t("braucht jemand wasser oder essen?", "fr"))
        self.assertEqual(self.t("ich bin gleich wieder da, kurz klo", "fr"),
                         "Je reviens tout de suite, pause toilettes")
        self.assertIn("par accident", self.t("hab ausversehen gepullt, sorry", "fr"))
        self.assertIn("fais un portail", self.t("kannst du mich porten nach orgrimmar?", "fr"))
        self.assertEqual(self.t("danke für die gruppe, hat spaß gemacht", "fr"),
                         "merci pour le groupe, c'était sympa")
        # Spanish -> French (no leading ¿, no "tira dados" vulgarity, no "cómo" -> "je mange")
        self.assertEqual(self.t("¿dónde está la entrada de la mazmorra?", "fr"),
                         "où est l'entrée de donjon?")
        self.assertEqual(self.t("tira dados por el botín", "fr"), "lancer les dés pour butin")
        self.assertNotIn("mange", self.t("no sé cómo llegar allí", "fr"))
        self.assertEqual(self.t("se ha caído el healer", "fr"), "déconnecté le healer")
        self.assertEqual(self.t("no tengo maná, esperad un segundo", "fr"),
                         "plus de mana, attendez une seconde")
        # Russian -> French
        self.assertIn("je n'arrive pas à suivre", self.t("помедленнее пожалуйста, не успеваю хилить", "fr"))
        self.assertIn("on attend", self.t("хил вылетел, ждем его", "fr"))
        self.assertIn("reculez", self.t("не стойте в огне, отходите!", "fr"))
        self.assertIn("par accident", self.t("извините, я случайно спулил", "fr"))
        self.assertIn("merci pour le groupe", self.t("спасибо за пати, всем удачи!", "fr"))
        self.assertNotIn("je je bois", self.t("нет маны, подождите секунду, я пью", "fr"))
        # French -> English / German / Spanish / Russian
        self.assertEqual(self.t("il faut couper le sort du boss", "en"),
                         "I have to interrupt spell of the boss")
        self.assertEqual(self.t("attends j'ai plus de mana je bois", "en"),
                         "Wait out of mana drinking")
        self.assertIn("danke für die gruppe", self.t("merci pour le groupe, bonne soirée !", "de"))
        self.assertIn("gracias por el grupo", self.t("merci pour le groupe, bonne soirée !", "es"))
        self.assertIn("спасибо за пати", self.t("merci pour le groupe, bonne soirée !", "ru"))


class Chat(unittest.TestCase):
    def setUp(self):
        self.lua, self.ns = load()
        self.W = self.lua.globals().W

    def test_group_message_gets_a_turquoise_line(self):
        self.W.group = self.lua.table_from({1: "Kevin"})
        line = self.lua.globals().chat("CHAT_MSG_PARTY", "wait for mana", "Kevin-Realm")
        self.assertTrue(line.startswith("|cff2ee6d6» Kevin : "))
        self.assertIn("Pause mana", line)

    def test_unknown_words_go_to_petit_oeil_without_names(self):
        g = self.lua.globals()
        self.lua.execute("got = {}; PetitOeilAPI = { word = function(w, lg) got[#got + 1] = lg .. ':' .. w end }")
        self.W.group = self.lua.table_from({1: "Privet Hello"})
        g.chat("CHAT_MSG_PARTY", "hello зюзюка кукарямба kevin", "Kevin-Realm")
        self.assertEqual(sorted(g.got.values()), ["ru:зюзюка", "ru:кукарямба"])
        # A whisper, /say or a public channel: nothing.
        self.lua.execute("got = {}")
        self.W.instance = True
        for event in ("CHAT_MSG_WHISPER", "CHAT_MSG_SAY"):
            g.chat(event, "зюзюка кукарямба", "Kevin-Realm")
        self.assertEqual(list(g.got.values()), [])
        # Petit Œil absent: nothing breaks.
        self.lua.execute("PetitOeilAPI = nil")
        g.chat("CHAT_MSG_PARTY", "зюзюка", "Kevin-Realm")

    def test_own_and_unknown_messages_get_nothing(self):
        g = self.lua.globals()
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "wait for mana", "Moi", None, ""))
        # By GUID, whatever name the client gave at login.
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "thanks", "Laura-Realm", None, "Player-1-0001"))
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "bonjour à tous", "Kevin"))

    def test_an_untranslated_line_says_why(self):
        g = self.lua.globals()
        grey = "|cff9d9d9d» Kevin : (non traduit : trop de mots inconnus)|r"
        # Another language, too many words the dictionary does not know: a short grey line, not silence.
        self.assertEqual(g.chat("CHAT_MSG_PARTY", "the zorglub blorf frobnicates quest", "Kevin-Realm"), grey)
        self.assertEqual(g.chat("CHAT_MSG_PARTY", "зюзюка кукарямба", "Kevin-Realm"), grey)
        # The reader's own language stays silent, even full of unknown words.
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "je zorglub les blorfs", "Kevin-Realm"))
        # The option turns it off.
        g.SlashCmdList.POLYGLOTTE("nontraduit")
        self.assertFalse(g.PolyglotteDB.untranslated)
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "the zorglub blorf frobnicates quest", "Kevin-Realm"))
        g.SlashCmdList.POLYGLOTTE("untranslated")
        self.assertTrue(g.PolyglotteDB.untranslated)

    def test_untranslated_in_english(self):
        lua, _ = load("deDE")
        lua.globals().SlashCmdList.POLYGLOTTE("lang en")
        line = lua.globals().chat("CHAT_MSG_PARTY", "zorglub blorf frobnique la quête", "Kevin")
        self.assertEqual(line, "|cff9d9d9d» Kevin: (not translated: too many unknown words)|r")

    def test_test_command_says_why(self):
        g = self.lua.globals()
        g.SlashCmdList.POLYGLOTTE("test the zorglub blorf frobnicates quest")
        self.assertIn("non traduit : trop de mots inconnus", self.W.printed[len(self.W.printed)])

    def test_say_only_inside_an_instance(self):
        g = self.lua.globals()
        self.assertIsNone(g.chat("CHAT_MSG_SAY", "wait", "Kevin"))
        self.W.instance = True
        self.assertIsNotNone(g.chat("CHAT_MSG_SAY", "wait", "Kevin"))

    def test_only_the_group_finding_channel(self):
        g = self.lua.globals()
        self.assertIsNone(g.chat("CHAT_MSG_CHANNEL", "lfm tank deadmines", "Kevin", "General"))
        self.assertIsNotNone(g.chat("CHAT_MSG_CHANNEL", "lfm tank deadmines", "Kevin", "LookingForGroup"))

    def test_off_says_nothing(self):
        self.lua.globals().SlashCmdList.POLYGLOTTE("off")
        self.assertIsNone(self.lua.globals().chat("CHAT_MSG_PARTY", "wait", "Kevin"))

    def test_secret_chat_values_are_passed_through_safely(self):
        self.lua.execute('function issecretvalue(v) return type(v) == "table" and v.__secret == true end')
        res = self.lua.eval("""
          (function()
            local s = { __secret = true }
            local cf = CreateFrame("Frame")
            return W.filters.CHAT_MSG_PARTY(cf, "CHAT_MSG_PARTY", s, s, "", "", "", "", 0, 0, s, nil, s, s)
          end)()
        """)
        self.assertFalse(res)


class Panel(unittest.TestCase):
    def setUp(self):
        self.lua, self.ns = load()
        self.g = self.lua.globals()
        self.W = self.g.W

    def test_shown_at_first_load_then_hidden_solo(self):
        panel = self.g.PolyglottePanel
        self.assertTrue(panel.shown)
        self.assertTrue(self.g.PolyglotteDB.welcomed)

    def test_sends_in_english(self):
        self.W.group = self.lua.table_from({1: "Hans", 2: "Kevin"})
        self.ns.send("mana")
        sent = self.W.sent[1]
        self.assertEqual(sent.channel, "PARTY")
        self.assertEqual(sent.msg, "Mana break")
        self.ns.send("thanks")
        self.assertEqual(self.W.sent[2].msg, "Thanks!")

    def test_a_click_says_what_was_sent(self):
        self.W.group = self.lua.table_from({1: "Hans"})
        before = len(self.W.printed)
        self.ns.send("ready")
        printed = [self.W.printed[k] for k in range(before + 1, len(self.W.printed) + 1)]
        self.assertEqual(printed, ["|cff2ee6d6Polyglotte|r Envoyé : Ready?"])
        self.assertEqual(len(self.W.sent), 1)
        # Nothing sent, nothing said as sent.
        self.W.group = self.lua.table_from({})
        self.ns.send("ready")
        self.assertNotIn("Envoyé", self.W.printed[len(self.W.printed)])

    def test_not_in_a_group(self):
        self.ns.send("ready")
        self.assertEqual(len(self.W.sent), 0)

    def test_chat_lockdown_blocks_send_cleanly(self):
        self.W.group = self.lua.table_from({1: "Hans"})
        self.lua.execute("C_ChatInfo.InChatMessagingLockdown = function() return true end")
        self.ns.send("mana")
        self.assertEqual(len(self.W.sent), 0)
        self.assertGreater(len(self.W.printed), 0)

    def test_close_and_reopen(self):
        self.g.SlashCmdList.POLYGLOTTE("panneau")
        self.assertFalse(self.g.PolyglotteDB.panel)
        self.assertFalse(self.g.PolyglottePanel.shown)
        self.g.SlashCmdList.POLYGLOTTE("panneau")
        self.assertTrue(self.g.PolyglotteDB.panel)
        self.assertTrue(self.g.PolyglottePanel.shown)


    def test_panel_on_but_hidden_alone_shows_at_the_first_command(self):
        panel = self.g.PolyglottePanel
        panel.welcome = None
        panel.shown = False  # on, hidden out of a group
        self.g.SlashCmdList.POLYGLOTTE("panel")
        self.assertTrue(self.g.PolyglotteDB.panel)
        self.assertTrue(panel.shown)


class Reach(unittest.TestCase):
    """First login in a language not translated, live restyle, refused arguments, scale, 5-language messages."""

    def said(self, lua):
        W = lua.globals().W
        return [W.printed[k] for k in range(1, len(W.printed) + 1)]

    def test_a_korean_client_is_told_once_it_reads_english(self):
        lua, _ = load("koKR")
        first = [l for l in self.said(lua) if "koKR" in l]
        self.assertEqual(len(first), 1)
        self.assertIn("/trad lang", first[0])
        # Said once: a second login (the flag is saved) is silent.
        lua.execute("W.printed = {}")
        lua.globals().fire("ADDON_LOADED", "Polyglotte")
        self.assertEqual([l for l in self.said(lua) if "koKR" in l], [])
        # A supported client is never told.
        lua2, _ = load("deDE")
        self.assertEqual([l for l in self.said(lua2) if "deDE" in l], [])

    def test_lang_and_color_rebuild_the_panel_at_once(self):
        lua, _ = load("frFR")
        g = lua.globals()
        lua.execute("btn = {}; for _, f in ipairs(W.frames) do if rawget(f, 'entry') then btn[#btn + 1] = f end end")
        buttons = [g.btn[k] for k in range(1, 13)]
        self.assertEqual(buttons[0].text, "Prêts ?")
        g.SlashCmdList.POLYGLOTTE("lang en")
        self.assertEqual(buttons[0].text, "Ready?")
        self.assertEqual(g.PolyglottePanel.title.text, "|cff2ee6d6Polyglotte|r")
        g.SlashCmdList.POLYGLOTTE("color ff0000")
        self.assertEqual(g.PolyglottePanel.title.text, "|cffff0000Polyglotte|r")
        self.assertEqual(g.PolyglottePanel.hint.text, "sends in English")

    def test_a_label_wider_than_119_widens_the_buttons(self):
        lua, _ = load("frFR")
        lua.execute("""
          for _, f in ipairs(W.frames) do
            if rawget(f, "entry") then f.GetFontString = function() return { GetStringWidth = function() return 160 end } end end
          end
          SlashCmdList.POLYGLOTTE("lang fr")
        """)
        g = lua.globals()
        self.assertEqual(g.PolyglottePanel.size_w, 2 * 178 + 24)

    def test_a_wrong_argument_says_what_was_wrong(self):
        lua, _ = load("enUS")
        g = lua.globals()
        for cmd, word in (("color red", "red"), ("lang ko", "ko"), ("scale 9", "9"), ("scale", "-"), ("frobnicate", "frobnicate")):
            lua.execute("W.printed = {}")
            g.SlashCmdList.POLYGLOTTE(cmd)
            lines = self.said(lua)
            self.assertIn("got: " + word if cmd != "frobnicate" else "unknown command: frobnicate", lines[0], cmd)
            # Then the help, so the player sees what is accepted.
            self.assertGreater(len(lines), 1 if cmd == "frobnicate" else 0)
        # Nothing was changed by the refused ones.
        self.assertIsNone(g.PolyglotteDB.color)
        self.assertIsNone(g.PolyglotteDB.scale)
        # A pipe typed by the player cannot become chat markup.
        lua.execute("W.printed = {}")
        g.SlashCmdList.POLYGLOTTE("color |cffff0000x")
        self.assertIn("||cffff0000x", self.said(lua)[0])

    def test_scale_is_saved_bounded_and_reset(self):
        lua, _ = load("enUS")
        g = lua.globals()
        g.SlashCmdList.POLYGLOTTE("scale 0,8")
        self.assertEqual(g.PolyglotteDB.scale, 0.8)
        self.assertEqual(g.PolyglottePanel.scale, 0.8)
        g.SlashCmdList.POLYGLOTTE("scale 2")
        self.assertEqual(g.PolyglotteDB.scale, 0.8)
        g.PolyglotteDB.pos = lua.table_from({1: "TOPLEFT", 2: "TOPLEFT", 3: 10, 4: -10})
        g.SlashCmdList.POLYGLOTTE("scale reset")
        self.assertIsNone(g.PolyglotteDB.scale)
        self.assertIsNone(g.PolyglotteDB.pos)

    def test_the_panel_shrinks_to_a_short_screen(self):
        lua, _ = load("enUS")
        lua.execute("UIParent.GetHeight = function() return 200 end")
        lua.globals().SlashCmdList.POLYGLOTTE("scale 1")
        # 6 rows: 202 high, the screen gives 200 - 40.
        self.assertAlmostEqual(lua.globals().PolyglottePanel.scale, 160 / 202, places=3)

    def test_a_broken_saved_position_does_not_raise(self):
        lua, _ = load("enUS")
        g = lua.globals()
        g.PolyglotteDB.pos = lua.table_from({1: "RIGHT"})
        g.SlashCmdList.POLYGLOTTE("scale 1")

    def test_chat_messages_in_german_spanish_russian(self):
        want = {
            "deDE": ("Gesendet: ", "der Chat ist in diesem Kampf gesperrt."),
            "esES": ("Enviado: ", "el chat está bloqueado durante este combate."),
            "ruRU": ("Отправлено: ", "чат заблокирован на время боя."),
        }
        for locale, (sent, locked) in want.items():
            lua, ns = load(locale)
            lua.globals().W.group = lua.table_from({1: "Hans"})
            lua.execute("W.printed = {}")
            ns.send("ready")
            self.assertIn(sent + "Ready?", self.said(lua)[0], locale)
            lua.execute("C_ChatInfo.InChatMessagingLockdown = function() return true end; W.printed = {}")
            ns.send("ready")
            self.assertIn(locked, self.said(lua)[0], locale)
            lua.execute("W.printed = {}")
            lua.globals().SlashCmdList.POLYGLOTTE("")
            self.assertGreater(len(self.said(lua)), 5)

    def test_every_message_has_its_five_languages(self):
        # Read from the source: each M row but "foreign" lists en, fr, de, es, ru.
        import re
        with open(os.path.join(ADDON, "Polyglotte.lua"), encoding="utf-8") as f:
            src = f.read()
        block = src[src.index("local M = {"):src.index("local INDEX")]
        parts = re.split(r"^	(\w+) = ", block, flags=re.M)[1:]
        rows = list(zip(parts[0::2], parts[1::2]))
        self.assertGreater(len(rows), 20)
        for name, body in rows:
            if name == "foreign":
                continue
            self.assertEqual(len(re.findall(r'"[^"]*"', body)), 5, name)


class StopAndMenu(unittest.TestCase):
    """Easy ON/OFF pause controls (panel button, slash aliases, TOC minimap addon menu)."""

    def test_panel_toggle_button_pauses_and_resumes(self):
        lua, _ = load("frFR")
        g = lua.globals()
        toggle = g.PolyglottePanel.toggle
        self.assertEqual(toggle.text, "|cff4cff4cON|r")
        # Click OFF: stops translation immediately and updates button text.
        toggle.scripts.OnClick(toggle)
        self.assertFalse(g.PolyglotteDB.on)
        self.assertEqual(toggle.text, "|cffff5555OFF|r")
        self.assertIsNone(g.chat("CHAT_MSG_PARTY", "wait for mana", "Kevin"))
        # Click ON: resumes translation.
        toggle.scripts.OnClick(toggle)
        self.assertTrue(g.PolyglotteDB.on)
        self.assertEqual(toggle.text, "|cff4cff4cON|r")
        self.assertIsNotNone(g.chat("CHAT_MSG_PARTY", "wait for mana", "Kevin"))

    def test_slash_pause_stop_resume_and_poly_alias(self):
        lua, _ = load("frFR")
        g = lua.globals()
        self.assertEqual(g.SLASH_POLYGLOTTE3, "/poly")
        for off_cmd in ("stop", "pause", "arret", "off"):
            g.SlashCmdList.POLYGLOTTE("on")
            g.SlashCmdList.POLYGLOTTE(off_cmd)
            self.assertFalse(g.PolyglotteDB.on, off_cmd)
            self.assertEqual(g.PolyglottePanel.toggle.text, "|cffff5555OFF|r")
        for on_cmd in ("start", "resume", "reprendre", "on"):
            g.SlashCmdList.POLYGLOTTE("off")
            g.SlashCmdList.POLYGLOTTE(on_cmd)
            self.assertTrue(g.PolyglotteDB.on, on_cmd)
            self.assertEqual(g.PolyglottePanel.toggle.text, "|cff4cff4cON|r")
        g.SlashCmdList.POLYGLOTTE("toggle")
        self.assertFalse(g.PolyglotteDB.on)
        g.SlashCmdList.POLYGLOTTE("toggle")
        self.assertTrue(g.PolyglotteDB.on)

    def test_paused_addon_does_not_auto_pop_panel_in_group(self):
        lua, _ = load("frFR")
        g = lua.globals()
        panel = g.PolyglottePanel
        panel.welcome = None
        g.W.group = lua.table_from({1: "Hans"})
        g.SlashCmdList.POLYGLOTTE("stop")
        self.assertFalse(panel.shown)
        # Re-enabling in a group brings the panel back.
        g.SlashCmdList.POLYGLOTTE("start")
        self.assertTrue(panel.shown)

    def test_toc_compartment_callbacks_and_no_taint(self):
        lua, _ = load("frFR")
        g = lua.globals()
        # Left-click toggles ON/OFF.
        g.Polyglotte_OnAddonCompartmentClick("Polyglotte", "LeftButton")
        self.assertFalse(g.PolyglotteDB.on)
        g.Polyglotte_OnAddonCompartmentClick("Polyglotte", "LeftButton")
        self.assertTrue(g.PolyglotteDB.on)
        # Right-click toggles panel.
        was_shown = g.PolyglottePanel.shown
        g.Polyglotte_OnAddonCompartmentClick("Polyglotte", "RightButton")
        self.assertNotEqual(g.PolyglottePanel.shown, was_shown)
        # Tooltip enter/leave works without errors.
        lua.execute("GameTooltip = { lines = {}, SetOwner = function() end, AddLine = function(self, s) self.lines[#self.lines + 1] = s end, Show = function() end, Hide = function() end }")
        g.Polyglotte_OnAddonCompartmentEnter("Polyglotte", g.UIParent)
        self.assertGreaterEqual(len(g.GameTooltip.lines), 3)
        g.Polyglotte_OnAddonCompartmentLeave()
        # TOC declares Author: Ludus and AddonCompartmentFunc; Lua never calls AddonCompartmentFrame:RegisterAddon.
        with open(os.path.join(ADDON, "Polyglotte.toc"), encoding="utf-8") as f:
            toc = f.read()
        with open(os.path.join(ADDON, "Polyglotte.lua"), encoding="utf-8") as f:
            code = f.read()
        self.assertIn("## Author: Ludus", toc)
        self.assertIn("## AddonCompartmentFunc: Polyglotte_OnAddonCompartmentClick", toc)
        self.assertNotIn("RegisterAddon", code)


if __name__ == "__main__":
    unittest.main()
