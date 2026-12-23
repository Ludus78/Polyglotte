-- Polyglotte: the dungeon group's chat in the reader's language. A message from another player in the
-- group, the instance, a whisper, the group-finding channel (or /say and /yell inside an instance) whose
-- words are in Dictionary.lua in another language gets a second line, in its own colour, with those
-- words in the reader's, when it understands most of the message (a sentence half in English, half in
-- French reads worse than the English alone). What the player writes is never translated. Nothing
-- leaves the game: no network, only the dictionary. The panel's buttons, labelled in the reader's
-- language, send the usual sentences in English, the language every group shares. /trad for its commands.

local ADDON, ns = ...

local LANGS = { "fr", "en", "de", "es", "ru" }
local LOCALES = { frFR = "fr", enUS = "en", enGB = "en", deDE = "de", esES = "es", esMX = "es", ruRU = "ru" }
local NAMES = { fr = "Français", en = "English", de = "Deutsch", es = "Español", ru = "Русский" }
local COLOR = "2ee6d6" -- turquoise: the game gives it to no channel (party is blue, raid orange, guild green, whisper pink)
-- A translation shows only when at most this share of the message's words is left in a language the
-- reader may not know: "can u les gars share all quête" helps no one.
local UNKNOWN_SHARE = 0.35
-- The group-finding channels, by their name in each language: what players write there is about dungeons.
local FINDING = { "lookingforgroup", "recherchedegroupe", "suchenachgruppe", "buscargrupo", "поиск" }

local db -- PolyglotteDB
local reader -- the language the player reads
local me
local index = {} -- first word of a form -> the forms that start with it, longest first
local own = {} -- language -> its forms, folded
local neutral = {} -- forms every player reads the same
local commonOf = {} -- language -> its own common words
local panel

-- ---------------------------------------------------------------- folding

-- Lowercase, no accents: "Prêts ?" and "prets" are the same form. string.lower knows ASCII only, so
-- Latin-1 letters and Cyrillic are folded by hand, two bytes at a time.
local FOLD = {}
do
	local plain = {
		[0xA0] = "a", [0xA1] = "a", [0xA2] = "a", [0xA3] = "a", [0xA4] = "a", [0xA5] = "a", [0xA6] = "ae", [0xA7] = "c",
		[0xA8] = "e", [0xA9] = "e", [0xAA] = "e", [0xAB] = "e", [0xAC] = "i", [0xAD] = "i", [0xAE] = "i", [0xAF] = "i",
		[0xB0] = "d", [0xB1] = "n", [0xB2] = "o", [0xB3] = "o", [0xB4] = "o", [0xB5] = "o", [0xB6] = "o",
		[0xB8] = "o", [0xB9] = "u", [0xBA] = "u", [0xBB] = "u", [0xBC] = "u", [0xBD] = "y", [0xBF] = "y",
	}
	for byte, letter in pairs(plain) do
		FOLD["\195" .. string.char(byte)] = letter
		FOLD["\195" .. string.char(byte - 0x20)] = letter -- its capital
	end
	FOLD["\195\159"] = "ss" -- ß
	FOLD["\197\147"], FOLD["\197\146"] = "oe", "oe" -- œ Œ
	for i = 0, 15 do
		FOLD["\208" .. string.char(0x90 + i)] = "\208" .. string.char(0xB0 + i) -- А..П
		FOLD["\208" .. string.char(0xA0 + i)] = "\209" .. string.char(0x80 + i) -- Р..Я
	end
	FOLD["\208\129"], FOLD["\209\145"] = "\208\181", "\208\181" -- Ё ё: е
end

-- Byte ranges, not %u or lower(): what the C library calls a capital depends on the PC's locale, and a
-- Windows one would take the bytes of "é" or "Ж" for Latin-1 capitals.
local function ascii(c) return string.char(c:byte() + 32) end
local function fold(s)
	return (s:gsub("[A-Z]", ascii):gsub("[\192-\223][\128-\191]", FOLD))
end

-- The game's markup out (colours, links, icons), and typographic punctuation as plain ASCII, so a
-- word is a run of letters and digits.
local function plain(s)
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
	s = s:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", "")
	s = s:gsub("\226\128[\152\153\154]", "'"):gsub("\226\128[\156\157\158]", '"'):gsub("\226\128\166", "...")
	s = s:gsub("\194[\171\187]", '"'):gsub("\194[\161\191]", ""):gsub("\194\160", " ")
	return s
end

-- Words, each with the separators before it, and what follows the last.
local function tokens(s)
	local list, pos = {}, 1
	while true do
		local a, b = s:find("[%w\128-\255]+", pos)
		if not a then break end
		local text = s:sub(a, b)
		list[#list + 1] = { sep = s:sub(pos, a - 1), text = text, norm = fold(text) }
		pos = b + 1
	end
	return list, s:sub(pos)
end

-- ---------------------------------------------------------------- the dictionary

local function forms(list)
	local out = {}
	for raw in (list or ""):gmatch("[^;]+") do
		raw = raw:gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
		local words = {}
		for _, t in ipairs((tokens(plain(raw)))) do words[#words + 1] = t.norm end
		if #words > 0 then out[#out + 1] = { raw = raw, words = words, key = table.concat(words, " ") } end
	end
	return out
end

local function build()
	for _, l in ipairs(LANGS) do own[l] = {} end
	for _, entry in ipairs(ns.WORDS) do
		entry.say = {}
		for _, l in ipairs(LANGS) do
			for i, f in ipairs(forms(entry[l])) do
				if i == 1 then entry.say[l] = f.raw end
				if not (entry.sayOnly and entry.sayOnly:find(l, 1, true)) then
					own[l][f.key] = true
					local first = f.words[1]
					index[first] = index[first] or {}
					table.insert(index[first], { words = f.words, key = f.key, entry = entry, lang = l })
				end
			end
		end
		for _, f in ipairs(forms(entry.all)) do
			neutral[f.key] = true
			local first = f.words[1]
			index[first] = index[first] or {}
			table.insert(index[first], { words = f.words, key = f.key, entry = entry, lang = "all" })
		end
	end
	for _, list in pairs(index) do
		table.sort(list, function(a, b) return #a.words > #b.words end)
	end
	for l, words in pairs(ns.COMMON) do
		commonOf[l] = {}
		for w in words:gmatch("%S+") do
			commonOf[l][fold(w)] = true
		end
	end
end

-- A single word that is a common word of a language none of the matched forms belong to is a
-- coincidence: a Spanish "los" is not a German "los". A Russian "и" is only Russian.
local function coincidence(key, found)
	for l, words in pairs(commonOf) do
		if words[key] then
			local ofL = false
			for _, f in ipairs(found) do
				if f.lang == l then ofL = true break end
			end
			if not ofL then return true end
		end
	end
	return false
end

-- ---------------------------------------------------------------- the word list

-- Lexicon.lua: each language's most used words, with their word in the others, for what the sentences above do
-- not cover. A language is read the first time a message needs it.
local FIELD = { en = 1, fr = 2, de = 3, es = 4, ru = 5 }
local lexicon = {} -- language -> folded form -> "en|fr|de|es|ru"
local function lexiconOf(l)
	local t = lexicon[l]
	if t then return t end
	t = {}
	for line in ((ns.LEXICON and ns.LEXICON[l]) or ""):gmatch("[^\n]+") do
		local list, words = line:match("^([^|]+)|(.*)$")
		if list then
			for f in list:gmatch("[^;]+") do t[f] = words end
		end
	end
	if ns.LEXICON then ns.LEXICON[l] = nil end -- read once: the text is no longer needed
	lexicon[l] = t
	return t
end

-- "house|maison|Haus|casa|дом" read in "fr": "maison"; nil when the line has none.
local function wordIn(words, to)
	local i = 0
	for w in (words .. "|"):gmatch("([^|]*)|") do
		i = i + 1
		if i == FIELD[to] then return w ~= "" and w or nil end
	end
end

-- Reads `words` in `to`, falling back through its English gloss when `Lexicon.lua` has no direct slot.
local function resolveWord(words, to)
	local text = wordIn(words, to)
	if text then return text end
	if to ~= "en" then
		local en = wordIn(words, "en")
		if en and en ~= "-" then
			local key = fold(en):gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", "")
			local bridge = lexiconOf("en")[key]
			if bridge then
				local piv = wordIn(bridge, to)
				if piv and piv ~= "-" then return piv end
			end
		end
	end
end

-- The longest form starting at word i: its length and the forms that match there.
local function longest(toks, i)
	local found, size = nil, 0
	for _, f in ipairs(index[toks[i].norm] or {}) do
		local n = #f.words
		if n < size then break end
		if i + n - 1 <= #toks then
			local same = true
			for k = 2, n do
				if toks[i + k - 1].norm ~= f.words[k] then same = false break end
			end
			if same then
				found = found or {}
				found[#found + 1] = f
				size = n
			end
		end
	end
	return found, size
end

-- The language a message is written in, by its words: each counts for every language that has it, a word
-- several share less. Multi-word dictionary expressions and exclusive core words reinforce the signal.
local function languageOf(toks)
	local score = {}
	local i = 1
	while i <= #toks do
		local found, size = longest(toks, i)
		if found and size >= 2 then
			local langs, seen = {}, {}
			for _, f in ipairs(found) do
				if f.lang ~= "all" and not seen[f.lang] then
					seen[f.lang] = true
					langs[#langs + 1] = f.lang
				end
			end
			if #langs > 0 then
				for _, l in ipairs(langs) do score[l] = (score[l] or 0) + size / #langs end
				i = i + size
			else
				i = i + 1
			end
		else
			local w = toks[i].norm
			if not neutral[w] and not w:match("^%d+$") then
				local has, n = {}, 0
				for _, l in ipairs(LANGS) do
					if own[l][w] or lexiconOf(l)[w] then has[#has + 1] = l n = n + 1 end
				end
				for _, l in ipairs(has) do score[l] = (score[l] or 0) + 1 / n end
				if #w >= 3 then
					local only
					for _, l in ipairs(LANGS) do
						if commonOf[l] and commonOf[l][w] then
							if only then only = false break end
							only = l
						end
					end
					if only then score[only] = (score[only] or 0) + 0.35 end
				end
			end
			i = i + 1
		end
	end
	local lang, best, second = nil, 0, 0
	for l, s in pairs(score) do
		if s > best then lang, best, second = l, s, best elseif s > second then second = s end
	end
	if best < 1 or best == second then return nil end
	return lang
end

-- The longest run of words from word i (`most` at most) the word list of `l` holds: its words and its length.
-- Multi-word matches whose target slot is empty are skipped so single-word translations can run instead.
local function lexiconAt(toks, i, l, most, to)
	local list = lexiconOf(l)
	for n = math.min(most or 3, #toks - i + 1), 1, -1 do
		local parts = {}
		for k = i, i + n - 1 do parts[#parts + 1] = toks[k].norm end
		local words = list[table.concat(parts, " ")]
		if words and (n == 1 or not to or resolveWord(words, to)) then
			return words, n
		end
	end
end

-- How the reader's sentence reads inside another: no trailing "!" or "?", no opening "¿" or "¡", and,
-- for a phrase (not a dungeon's or a zone's name), a lowercase first letter after the start. Spaces are
-- named, not %s: on Windows the C library takes byte 0xA0 (the end of "à") for a space.
local function inline(entry, text, first)
	text = text:gsub("^\194[\161\191]", ""):gsub("[ \t!%?%.]+$", "")
	if not first and not entry.id:match("^[dz]_") then
		text = text:gsub("^([A-Z])([a-z])", function(a, b) return ascii(a) .. b end)
	end
	return text
end

--- Translates `msg` for `to`: the message with the words of another language in that one, and the
--- language they came from; nil when nothing in it is foreign to the reader, or when too many of its
--- words are unknown to the dictionary for the result to read as a sentence. In that last case, for a
--- line that is not in the reader's language, nil, the language it seems to be in, and "unknown": the
--- chat says the line was not translated and why, rather than nothing.
function ns.translate(msg, to)
	to = to or reader
	local toks, tail = tokens(plain(msg or ""))
	local out, i, changed, from = {}, 1, false, {}
	local words, unknown, link, prevOmitted = 0, 0, false, false
	-- The word list helps only a message in another language than the reader's.
	local src = languageOf(toks)
	local seen = src
	if src == to then src = nil end
	-- A line in capitals is shouted, not full of names.
	local shouted = true
	for _, t in ipairs(toks) do
		if t.text == t.norm and t.norm:find("[%a\128-\255]") then shouted = false break end
	end
	-- A run of the word list's words stops before a link, the end of a sentence and a dictionary sentence:
	-- those come first.
	local function most(at)
		local n = 1
		for k = at + 1, math.min(at + 2, #toks) do
			if toks[k].sep:find("[%[%]%.!%?]") or longest(toks, k) then break end
			n = n + 1
		end
		return n
	end
	-- Avoid gluing two separately translated contraction halves with a stray apostrophe ("I'have"),
	-- and drop Spanish opening punctuation (¿ / ¡) when translating to another language.
	local function cleanSep(sep, translated)
		if to ~= "es" then sep = sep:gsub("\194[\161\191]", "") end
		if sep == "'" then
			if prevOmitted then return "" end
			if translated then return " " end
		end
		return sep
	end
	while i <= #toks do
		local found, size = longest(toks, i)
		local t = toks[i]
		-- An item's or a quest's name between brackets is a name, not words to understand.
		if t.sep:find("%[[^%]]*$") then link = true elseif t.sep:find("%]") then link = false end
		-- A 1-word dictionary hit from a third language ("wé" for English "we", "si" in French) yields to `src`.
		if found and size == 1 and src then
			local hasSrc = false
			for _, f in ipairs(found) do
				if f.lang == src or f.lang == "all" then hasSrc = true break end
			end
			if (not hasSrc or (not own[to][found[1].key] and coincidence(found[1].key, found)))
				and lexiconAt(toks, i, src, 1, to) then
				found = nil
			end
		end
		local lex, lexSize
		-- A capital inside a sentence is a name ("Tom", a player), German nouns and "I" aside: kept as it is,
		-- neither understood nor unknown.
		local name = i > 1 and src ~= "de" and t.text ~= "I" and not shouted and not t.sep:find("[%.!%?]")
			and (t.text:find("^[A-Z]") or t.text:find("^\195[\128-\158]") or t.text:find("^\208[\128-\175]"))
		if not found and src and not link and not name then lex, lexSize = lexiconAt(toks, i, src, most(i), to) end
		if not found and name and src then
			out[#out + 1] = cleanSep(t.sep, false) .. t.text
			prevOmitted = false
			i = i + 1
		elseif lex then
			words = words + lexSize
			local text = resolveWord(lex, to)
			local original = {}
			for k = i, i + lexSize - 1 do original[#original + 1] = (k == i and "" or toks[k].sep) .. toks[k].text end
			local key = {}
			for k = i, i + lexSize - 1 do key[#key + 1] = toks[k].norm end
			if text == "-" then
				-- A word the reader's language goes without (an article in Russian): understood, left out.
				from[src] = (from[src] or 0) + 1
				prevOmitted = true
			elseif text and fold(text):gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", "") ~= table.concat(key, " ") then
				out[#out + 1] = cleanSep(t.sep, true) .. text
				changed = true
				from[src] = (from[src] or 0) + 1
				prevOmitted = false
			else
				out[#out + 1] = cleanSep(t.sep, false) .. table.concat(original)
				-- No word for the reader: still a word of a language the reader may not know.
				if not text then unknown = unknown + lexSize end
				prevOmitted = false
			end
			i = i + lexSize
		elseif not found then
			out[#out + 1] = cleanSep(t.sep, false) .. t.text
			if not link and not t.norm:match("^%d+$") then
				words = words + 1
				if not (commonOf[to] and commonOf[to][t.norm]) then unknown = unknown + 1 end
			end
			prevOmitted = false
			i = i + 1
		else
			words = words + size
			local key = found[1].key
			local known = neutral[key] or own[to][key] or (size == 1 and coincidence(key, found))
			local entry = found[1].entry
			local text = not known and (entry.say[to] or entry.say.en)
			if text and fold(text):gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", "") == key then text = nil end
			local original = {}
			for k = i, i + size - 1 do original[#original + 1] = (k == i and "" or toks[k].sep) .. toks[k].text end
			if text then
				out[#out + 1] = cleanSep(t.sep, true) .. inline(entry, text, i == 1)
				changed = true
				for _, f in ipairs(found) do
					if f.lang ~= "all" then from[f.lang] = (from[f.lang] or 0) + 1 end
				end
			else
				out[#out + 1] = cleanSep(t.sep, false) .. table.concat(original)
			end
			prevOmitted = false
			i = i + size
		end
	end
	local lang, best = nil, 0
	for l, n in pairs(from) do
		if n > best then lang, best = l, n end
	end
	if unknown > words * UNKNOWN_SHARE then
		-- Another language than the reader's: by its words, by the few the dictionary turned, or, for a
		-- reader of a Latin alphabet, by Cyrillic letters on most of its words.
		local cyrillic = 0
		for _, t in ipairs(toks) do
			if t.norm:find("[\208\209]") then cyrillic = cyrillic + 1 end
		end
		local foreign = (seen and seen ~= to) or (not seen and changed)
			or (to ~= "ru" and cyrillic > 0 and cyrillic * 2 >= #toks)
		if foreign then return nil, (seen ~= to and seen) or (cyrillic > 0 and "ru") or lang, "unknown" end
		return nil
	end
	if not changed then return nil end
	-- A first word left out (a Russian reader's "a") leaves the space before the next one.
	return (table.concat(out) .. tail):gsub("^ +", ""), lang
end

-- A word the dictionary may one day hold: folded Latin or Cyrillic letters only, 2 to 30 of them.
local function plainWord(w)
	local rest, latin = w:gsub("[a-z]", "")
	local rest2, low = rest:gsub("\208[\176-\191]", "")
	local rest3, high = rest2:gsub("\209[\128-\143]", "")
	local n = latin + low + high
	return rest3 == "" and n >= 2 and n <= 30
end
-- A capital, Latin (A-Z, À-Þ) or Cyrillic (Ѐ-Я): the word may be a name.
local function capital(s) return s:find("^[A-Z]") or s:find("^\195[\128-\158]") or s:find("^\208[\128-\175]") end

--- The words of `msg` that the dictionary does not know, for the dictionary to grow: each alone, once,
--- in no order, so the line cannot be put back together. The language they were read as: Russian for
--- a line in Cyrillic, else the language most of its known words are in, clearly; nil (and no words)
--- when it is the reader's own or cannot be told. `skip` holds folded names to leave out (the writer,
--- the group); a capitalised word, wherever it stands, may be a name and is left out too.
function ns.unknownWords(msg, to, skip)
	to = to or reader
	local toks = tokens(plain(msg or ""))
	local unknownAt, from, cyrillic, link, i = {}, {}, 0, false, 1
	while i <= #toks do
		local t = toks[i]
		if t.sep:find("%[[^%]]*$") then link = true elseif t.sep:find("%]") then link = false end
		if t.norm:find("[\208\209]") then cyrillic = cyrillic + 1 end
		local found, size = longest(toks, i)
		if found then
			for _, f in ipairs(found) do
				if f.lang ~= "all" then from[f.lang] = (from[f.lang] or 0) + 1 end
			end
			i = i + size
		else
			local w = t.norm
			if not link and plainWord(w) and not (skip and skip[w]) and not capital(t.text) then
				unknownAt[i] = w
			end
			i = i + 1
		end
	end
	local lang
	if cyrillic > 0 and cyrillic * 2 >= #toks then
		lang = "ru"
	else
		local best, second = 0, 0
		for l, n in pairs(from) do
			if n > best then lang, best, second = l, n, best elseif n > second then second = n end
		end
		if best < 2 or best == second then lang = nil end
	end
	if not lang or lang == to then return nil end
	local list, seen, known = {}, {}, lexiconOf(lang)
	for k = 1, #toks do
		local w = unknownAt[k]
		if w and not seen[w] and not known[w] then
			seen[w] = true
			list[#list + 1] = w
		end
	end
	if #list == 0 then return nil end
	for k = #list, 2, -1 do
		local j = math.random(k)
		list[k], list[j] = list[j], list[k]
	end
	return lang, list
end

-- ---------------------------------------------------------------- saying

local function open(v)
	if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
	return v
end
-- What the addon says in chat and on the panel, in the five languages it reads; any other client reads
-- English. Each row is {en, fr, de, es, ru}; %s is filled by T().
local M = {
	welcome = {
		"is on: the dungeon group's words show in your language, in this colour. /trad for the options.",
		"est actif : les mots du groupe de donjon s'affichent dans ta langue, dans cette couleur. /trad pour les options.",
		"ist aktiv: die Worte der Dungeongruppe erscheinen in deiner Sprache, in dieser Farbe. /trad zeigt die Optionen.",
		"está activo: las palabras del grupo de mazmorra aparecen en tu idioma, en este color. /trad muestra las opciones.",
		"включён: слова группы в подземелье показываются на вашем языке этим цветом. /trad открывает настройки.",
	},
	-- A client in a language the addon does not read (ko, zh, pt, it...): said once, in English, with the way out.
	foreign = {
		"your game is in %s, which Polyglotte does not translate yet: it reads English. /trad lang fr | en | de | es | ru picks another.",
	},
	nogroup = {
		"you are not in a group.", "tu n'es pas en groupe.", "du bist nicht in einer Gruppe.",
		"no estás en un grupo.", "ты не в группе.",
	},
	locked = {
		"chat is locked during this fight.", "le chat est verrouillé pendant ce combat.",
		"der Chat ist in diesem Kampf gesperrt.", "el chat está bloqueado durante este combate.",
		"чат заблокирован на время боя.",
	},
	sent = { "Sent: ", "Envoyé : ", "Gesendet: ", "Enviado: ", "Отправлено: " },
	closed = {
		"panel hidden. /trad panel brings it back.", "panneau masqué. /trad panneau pour le rouvrir.",
		"Fenster ausgeblendet. /trad panel zeigt es wieder.", "panel oculto. /trad panel lo vuelve a mostrar.",
		"панель скрыта. /trad panel вернёт её.",
	},
	hint = { "sends in English", "envoie en anglais", "sendet auf Englisch", "envía en inglés", "отправляет по-английски" },
	tip = { "Sends to the group:", "Envoie au groupe :", "Sendet an die Gruppe:", "Envía al grupo:", "Отправляет группе:" },
	untranslated = {
		"(not translated: too many unknown words)", "(non traduit : trop de mots inconnus)",
		"(nicht übersetzt: zu viele unbekannte Wörter)", "(sin traducir: demasiadas palabras desconocidas)",
		"(не переведено: слишком много незнакомых слов)",
	},
	on = { "on.", "activé.", "an.", "activado.", "включено." },
	off = { "off.", "désactivé.", "aus.", "desactivado.", "выключено." },
	shown = { "panel shown.", "panneau affiché.", "Fenster angezeigt.", "panel mostrado.", "панель показана." },
	hidden = { "panel hidden.", "panneau masqué.", "Fenster ausgeblendet.", "panel oculto.", "панель скрыта." },
	colorOk = { "this colour.", "cette couleur.", "diese Farbe.", "este color.", "этот цвет." },
	untrOn = {
		"lines that could not be translated are said, in grey.", "les lignes non traduites sont signalées, en gris.",
		"nicht übersetzte Zeilen werden grau gemeldet.", "las líneas sin traducir se avisan, en gris.",
		"непереведённые строки отмечаются серым.",
	},
	untrOff = {
		"lines that could not be translated stay silent.", "les lignes non traduites ne sont plus signalées.",
		"nicht übersetzte Zeilen bleiben still.", "las líneas sin traducir ya no se avisan.",
		"непереведённые строки не отмечаются.",
	},
	nothing = { "nothing to translate.", "rien à traduire.", "nichts zu übersetzen.", "nada que traducir.", "нечего переводить." },
	scaleOk = { "panel scale %s.", "échelle du panneau %s.", "Fenstergröße %s.", "escala del panel %s.", "масштаб панели %s." },
	resetOk = {
		"panel position and scale reset.", "position et échelle du panneau réinitialisées.",
		"Position und Größe des Fensters zurückgesetzt.", "posición y escala del panel restablecidas.",
		"положение и масштаб панели сброшены.",
	},
	badLang = {
		"language needed: fr, en, de, es, ru or auto (got: %s).", "langue attendue : fr, en, de, es, ru ou auto (reçu : %s).",
		"Sprache nötig: fr, en, de, es, ru oder auto (erhalten: %s).", "falta el idioma: fr, en, de, es, ru o auto (recibido: %s).",
		"нужен язык: fr, en, de, es, ru или auto (получено: %s).",
	},
	badColor = {
		"a colour is 6 hex digits, like 2ee6d6 (got: %s).", "une couleur fait 6 chiffres hexadécimaux, comme 2ee6d6 (reçu : %s).",
		"eine Farbe hat 6 Hex-Ziffern, z. B. 2ee6d6 (erhalten: %s).", "un color son 6 dígitos hexadecimales, como 2ee6d6 (recibido: %s).",
		"цвет — 6 шестнадцатеричных цифр, например 2ee6d6 (получено: %s).",
	},
	badScale = {
		"scale is a number from 0.6 to 1.5 (got: %s).", "l'échelle est un nombre de 0,6 à 1,5 (reçu : %s).",
		"die Größe ist eine Zahl von 0,6 bis 1,5 (erhalten: %s).", "la escala es un número de 0,6 a 1,5 (recibido: %s).",
		"масштаб — число от 0,6 до 1,5 (получено: %s).",
	},
	badVerb = {
		"unknown command: %s.", "commande inconnue : %s.", "unbekannter Befehl: %s.", "comando desconocido: %s.",
		"неизвестная команда: %s.",
	},
	hIntro = {
		"translates the dungeon group's words into your language: ", "traduit les mots du groupe de donjon dans ta langue : ",
		"übersetzt die Worte der Dungeongruppe in deine Sprache: ", "traduce las palabras del grupo de mazmorra a tu idioma: ",
		"переводит слова группы в подземелье на ваш язык: ",
	},
	hOff = { " (off)", " (désactivé)", " (aus)", " (desactivado)", " (выкл.)" },
	hPanel = {
		"  /trad panel: show or hide the panel", "  /trad panneau : afficher ou masquer le panneau",
		"  /trad panel: Fenster zeigen oder verbergen", "  /trad panel: mostrar u ocultar el panel",
		"  /trad panel: показать или скрыть панель",
	},
	hLang = {
		"  /trad lang fr | en | de | es | ru | auto", "  /trad langue fr | en | de | es | ru | auto",
		"  /trad lang fr | en | de | es | ru | auto", "  /trad lang fr | en | de | es | ru | auto",
		"  /trad lang fr | en | de | es | ru | auto",
	},
	hColor = {
		"  /trad color RRGGBB (now ", "  /trad couleur RRGGBB (actuelle ", "  /trad color RRGGBB (jetzt ",
		"  /trad color RRGGBB (ahora ", "  /trad color RRGGBB (сейчас ",
	},
	hScale = {
		"  /trad scale 0.6-1.5 | reset: panel size and position", "  /trad echelle 0,6-1,5 | reset : taille et position du panneau",
		"  /trad scale 0.6-1.5 | reset: Größe und Position des Fensters", "  /trad scale 0.6-1.5 | reset: tamaño y posición del panel",
		"  /trad scale 0.6-1.5 | reset: размер и положение панели",
	},
	hUntr = {
		"  /trad untranslated: say when a line in another language could not be translated (now ",
		"  /trad nontraduit : signaler une ligne dans une autre langue qui n'a pas pu être traduite (actuellement ",
		"  /trad untranslated: melden, wenn eine fremdsprachige Zeile nicht übersetzt werden konnte (jetzt ",
		"  /trad untranslated: avisar cuando una línea en otro idioma no se pudo traducir (ahora ",
		"  /trad untranslated: сообщать, если строку на другом языке не удалось перевести (сейчас ",
	},
	hTest = {
		"  /trad test <text>: what Polyglotte shows for it", "  /trad test <texte> : ce que Polyglotte en affiche",
		"  /trad test <Text>: was Polyglotte dazu anzeigt", "  /trad test <texto>: lo que Polyglotte muestra",
		"  /trad test <текст>: что Polyglotte покажет",
	},
	yes = { "on", "activé", "an", "activado", "вкл." },
	no = { "off", "désactivé", "aus", "desactivado", "выкл." },
	toggleOnTip = {
		"Translation is ON. Click to pause Polyglotte.", "Traduction active. Cliquer pour arrêter Polyglotte.",
		"Übersetzung ist AN. Klicken zum Pausieren.", "Traducción activa. Clic para detener Polyglotte.",
		"Перевод включён. Нажмите, чтобы остановить Polyglotte.",
	},
	toggleOffTip = {
		"Translation is OFF. Click to resume Polyglotte.", "Traduction arrêtée. Cliquer pour réactiver Polyglotte.",
		"Übersetzung ist AUS. Klicken zum Fortsetzen.", "Traducción detenida. Clic para reanudar Polyglotte.",
		"Перевод выключен. Нажмите, чтобы возобновить Polyglotte.",
	},
	compLeft = {
		"Left-click: turn translation on or off", "Clic gauche : activer ou arrêter la traduction",
		"Linksklick: Übersetzung ein- oder ausschalten", "Clic izquierdo: activar o detener la traducción",
		"ЛКМ: включить или выключить перевод",
	},
	compRight = {
		"Right-click: show or hide the quick-call panel", "Clic droit : afficher ou masquer le panneau",
		"Rechtsklick: Fenster zeigen oder verbergen", "Clic derecho: mostrar u ocultar el panel",
		"ПКМ: показать или скрыть панель",
	},
	hToggle = {
		"  /trad on | off | toggle (or /poly stop)", "  /trad on | off | pause | toggle (ou /poly stop)",
		"  /trad on | off | toggle (oder /poly stop)", "  /trad on | off | toggle (o /poly stop)",
		"  /trad on | off | toggle (или /poly stop)",
	},
}
local INDEX = { en = 1, fr = 2, de = 3, es = 4, ru = 5 }
local function T(key, ...)
	local row = M[key]
	local text = row[INDEX[reader] or 1] or row[1]
	if select("#", ...) > 0 then text = text:format(...) end
	return text
end
-- What a player typed, safe to print (the chat reads a pipe as markup).
local function typed(s)
	s = tostring(s or "")
	local out = (s == "" and "-" or s):gsub("|", "||")
	return out
end
local function color() return (db and db.color) or COLOR end
local function say(text) print("|cff" .. color() .. "Polyglotte|r " .. text) end
-- The game's own grey (a poor item's, 9d9d9d: 7.7:1 on the chat's black) for a line that says only why
-- nothing was translated: read when looked for, never mistaken for a translation.
local GREY = "9d9d9d"
local function untranslated() return T("untranslated") end
-- "» Kevin : " in French, "» Kevin: " in the other languages.
local function byline(name) return "» " .. name .. (reader == "fr" and " : " or ": ") end
local function short(name)
	name = open(name)
	return type(name) == "string" and (Ambiguate and Ambiguate(name, "short") or name:match("^[^-]+")) or nil
end

local function inInstance()
	local inside = IsInInstance and IsInInstance()
	return inside and true or false
end

local function groupChannel()
	if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
	if IsInRaid and IsInRaid() then return "RAID" end
	if IsInGroup and IsInGroup() then return "PARTY" end
end

-- One of the panel's sentences, in English, to the group.
function ns.send(id)
	local entry
	for _, e in ipairs(ns.WORDS) do
		if e.id == id then entry = e break end
	end
	if not entry then return end
	local channel = groupChannel()
	if not channel then return say(T("nogroup")) end
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
		return say(T("locked"))
	end
	-- The namespaced call where the client has it, the old global otherwise.
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G["SendChatMessage"]
	-- Once, in the player's own chat frame only: the click did something, and this is what the group read.
	if send and pcall(send, entry.say.en, channel) then
		say(T("sent") .. entry.say.en)
	end
end

-- Whether a chat line is the player's own: by GUID where the event gives it, by name otherwise, the
-- name read now (at login the client may not know it yet).
local function mine(name, guid)
	guid = open(guid)
	if type(guid) == "string" and guid ~= "" and UnitGUID then
		local own = open(UnitGUID("player"))
		if own then return guid == own end
	end
	me = short(UnitName("player")) or me
	return name == me
end

-- ---------------------------------------------------------------- reading

local function wanted(event, channelBase)
	if event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" then return inInstance() end
	if event == "CHAT_MSG_CHANNEL" then
		local name = fold(channelBase or ""):gsub("[%s%p]", "")
		for _, f in ipairs(FINDING) do
			if name:find(f, 1, true) then return true end
		end
		return false
	end
	return true
end

-- The words of a line the dictionary does not know, handed to Petit Œil when it is installed: it
-- notes them, and WowAddons sends them only when the player ticked its box. The group's chat only (no
-- whisper, /say, /yell nor public channel); never the writer, the group's names, the line nor the channel.
local GROUP = {
	CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true, CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true,
	CHAT_MSG_RAID_WARNING = true, CHAT_MSG_INSTANCE_CHAT = true, CHAT_MSG_INSTANCE_CHAT_LEADER = true,
}
local function collect(event, msg, name)
	if not GROUP[event] then return end
	local api = type(PetitOeilAPI) == "table" and PetitOeilAPI.word
	if type(api) ~= "function" then return end
	-- WoW Forever names may have a first name and a surname: each of their words is left out.
	local skip = {}
	local function leave(n)
		if n then for w in fold(n):gmatch("[%w\128-\255]+") do skip[w] = true end end
	end
	leave(name)
	me = short(UnitName("player")) or me
	leave(me)
	local raid = IsInRaid and IsInRaid()
	for k = 1, raid and 40 or 4 do leave(short(UnitName((raid and "raid" or "party") .. k))) end
	local lang, words = ns.unknownWords(msg, nil, skip)
	for _, w in ipairs(words or {}) do pcall(api, w, lang) end
end

local last = { id = nil, line = nil }
local shown = {} -- chat frame -> line ids already followed by their translation

local function filter(frame, event, msg, author, ...)
	if not db or not db.on then return false end
	msg = open(msg)
	if type(msg) ~= "string" then return false end
	local name = short(author)
	local channelBase = open(select(7, ...))
	local lineID = open(select(9, ...))
	local guid = open(select(10, ...))
	if not name or mine(name, guid) then return false end
	if not wanted(event, channelBase) then return false end
	local line
	if lineID and last.id == lineID then
		line = last.line
	else
		if lineID then collect(event, msg, name) end
		local text, _, why = ns.translate(msg)
		if text then
			line = "|cff" .. color() .. byline(name) .. text:gsub("|", "||") .. "|r"
		elseif why and db.untranslated then
			line = "|cff" .. GREY .. byline(name) .. untranslated() .. "|r"
		end
		last.id, last.line = lineID, line
	end
	if line then
		shown[frame] = shown[frame] or {}
		local seen = shown[frame]
		if lineID and seen[lineID] then return false end
		if lineID then seen[lineID] = true end
		C_Timer.After(0, function() frame:AddMessage(line) end)
	end
	return false
end

-- ---------------------------------------------------------------- the panel

local function savePosition(f)
	local point, _, relative, x, y = f:GetPoint(1)
	db.pos = { point, relative, x, y }
end

local SCALE_MIN, SCALE_MAX = 0.6, 1.5
-- A panel taller than the screen minus this (the chat box, the action bars) is shrunk to fit.
local SCREEN_MARGIN = 40

-- Anchor and scale from the saved settings. A saved position that is not a valid anchor (a hand-edited or
-- older file) falls back to the default instead of raising an error at login; the frame is clamped to
-- the screen, so a resolution change cannot strand it.
local function place(f)
	local pos = db.pos
	f:ClearAllPoints()
	if type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
		and tonumber(pos[3]) and tonumber(pos[4]) and math.abs(pos[3]) < 5000 and math.abs(pos[4]) < 5000 then
		f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 80)
	end
	local scale = math.max(SCALE_MIN, math.min(SCALE_MAX, tonumber(db.scale) or 1))
	local h = UIParent.GetHeight and UIParent:GetHeight()
	if type(h) == "number" and h > 0 and f.fullHeight then
		scale = math.min(scale, (h - SCREEN_MARGIN) / f.fullHeight)
	end
	f:SetScale(scale)
end

local function visible()
	if not db or not db.panel then return false end
	if panel and panel.welcome == true then return true end
	if not db.on then return false end
	return panel and ((IsInGroup and IsInGroup()) or inInstance())
end

local function refresh()
	if not panel then return end
	if visible() then
		panel:Show()
	else
		panel:Hide()
	end
end

local function updateToggle(f)
	if not f or not f.toggle then return end
	local on = not db or db.on ~= false
	f.toggle:SetText(on and "|cff4cff4cON|r" or "|cffff5555OFF|r")
	if f.SetBackdropBorderColor then
		if on then
			local hex = color()
			f:SetBackdropBorderColor(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, 1)
		else
			f:SetBackdropBorderColor(0.55, 0.55, 0.55, 1)
		end
	end
end

-- Everything on the panel that depends on the language, the colour or the scale, so a command changes
-- them at once instead of at the next /reload. The buttons are as wide as their longest label.
local function restyle(f)
	local hex = color()
	f.title:SetText("|cff" .. hex .. "Polyglotte|r")
	f.hint:SetText(T("hint"))
	updateToggle(f)
	local wide = 119
	for _, b in ipairs(f.buttons) do
		b:SetText(b.entry.say[reader] or b.entry.say.en)
		local fs = b:GetFontString()
		local w = fs and fs.GetStringWidth and fs:GetStringWidth()
		if type(w) == "number" then wide = math.max(wide, math.min(220, math.ceil(w) + 18)) end
	end
	for n, b in ipairs(f.buttons) do
		local col, row = (n - 1) % 2, math.floor((n - 1) / 2)
		b:SetSize(wide, 22)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 10 + col * (wide + 4), -32 - row * 25)
	end
	f:SetSize(2 * wide + 24, f.fullHeight)
	place(f)
end

local function setEnabled(state)
	db.on = state and true or false
	if panel then updateToggle(panel) end
	refresh()
	return say(db.on and T("on") or T("off"))
end

local makePanel
local function togglePanel()
	if not panel then makePanel() end
	-- On, but hidden out of a group: the command shows it now rather than turning it off (the
	-- first /trad panel said "panel hidden" and showed nothing).
	if db.panel and not panel:IsShown() then
		panel.welcome = true
		refresh()
		return say(T("shown"))
	end
	db.panel = not db.panel
	panel.welcome = db.panel or nil
	refresh()
	return say(db.panel and T("shown") or T("hidden"))
end

makePanel = function()
	local quick = {}
	for _, e in ipairs(ns.WORDS) do
		if e.q then quick[#quick + 1] = e end
	end
	table.sort(quick, function(a, b) return a.q < b.q end)
	local rows = math.ceil(#quick / 2)
	local f = CreateFrame("Frame", "PolyglottePanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f.fullHeight = 52 + rows * 25
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition(self)
	end)
	if f.SetBackdrop then
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 14,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		f:SetBackdropColor(0.02, 0.07, 0.08, 0.92)
	end

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.title:SetPoint("TOPLEFT", 12, -10)
	f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.hint:SetPoint("LEFT", f.title, "RIGHT", 8, 0)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", function()
		db.panel = false
		f.welcome = nil
		refresh()
		say(T("closed"))
	end)

	local toggle = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	toggle:SetSize(40, 18)
	toggle:SetPoint("RIGHT", close, "LEFT", -2, 0)
	local tfs = toggle:GetFontString()
	if tfs and GameFontHighlightSmall then tfs:SetFontObject(GameFontHighlightSmall) end
	toggle:SetScript("OnClick", function()
		setEnabled(not db.on)
	end)
	toggle:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Polyglotte")
		GameTooltip:AddLine(db.on and T("toggleOnTip") or T("toggleOffTip"), 1, 1, 1, true)
		GameTooltip:Show()
	end)
	toggle:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	f.toggle = toggle

	f.buttons = {}
	for n, e in ipairs(quick) do
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b.entry = e
		f.buttons[n] = b
		local fs = b:GetFontString()
		if fs and GameFontHighlightSmall then fs:SetFontObject(GameFontHighlightSmall) end
		b:SetScript("OnClick", function() ns.send(e.id) end)
		b:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:AddLine(T("tip"))
			GameTooltip:AddLine(e.say.en, 1, 1, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	end
	panel = f
	restyle(f)
	return f
end

-- ---------------------------------------------------------------- commands

local function help()
	say(T("hIntro") .. NAMES[reader] .. (db.on and "" or T("hOff")))
	print(T("hToggle"))
	print(T("hPanel"))
	print(T("hLang"))
	print(T("hColor") .. "|cff" .. color() .. color() .. "|r)")
	print(T("hScale"))
	print(T("hUntr") .. (db.untranslated and T("yes") or T("no")) .. ")")
	print(T("hTest"))
end

-- A wrong argument says what was wrong, then what is expected: the help alone does not tell which word was refused.
local function refuse(key, what)
	say(T(key, typed(what)))
end

local function command(msg)
	msg = (msg or ""):gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
	local verb, rest = msg:match("^(%S*)%s*(.-)$")
	local shown = verb
	verb = fold(verb or "")
	if verb == "on" or verb == "start" or verb == "resume" or verb == "reprendre" or verb == "activer" then
		return setEnabled(true)
	elseif verb == "off" or verb == "stop" or verb == "pause" or verb == "arret" or verb == "arreter" or verb == "desactiver" then
		return setEnabled(false)
	elseif verb == "toggle" then
		return setEnabled(not db.on)
	elseif verb == "panneau" or verb == "panel" then
		return togglePanel()
	elseif verb == "langue" or verb == "lang" or verb == "language" then
		local want = fold(rest)
		if want == "auto" then
			db.lang = nil
		elseif NAMES[want] then
			db.lang = want
		else
			return refuse("badLang", rest)
		end
		reader = db.lang or LOCALES[GetLocale()] or "en"
		if panel then restyle(panel) end
		return say(NAMES[reader])
	elseif verb == "couleur" or verb == "color" or verb == "colour" then
		local hex = rest:match("^#?(%x%x%x%x%x%x)$")
		if not hex then return refuse("badColor", rest) end
		db.color = hex:lower()
		if panel then restyle(panel) end
		return say(T("colorOk"))
	elseif verb == "echelle" or verb == "scale" or verb == "reset" or verb == "reinitialiser" then
		if verb == "reset" or verb == "reinitialiser" or fold(rest) == "reset" then
			db.pos, db.scale = nil, nil
			if panel then restyle(panel) end
			return say(T("resetOk"))
		end
		local n = tonumber((rest:gsub(",", ".")))
		if not n or n < SCALE_MIN or n > SCALE_MAX then return refuse("badScale", rest) end
		db.scale = n
		if panel then restyle(panel) end
		return say(T("scaleOk", tostring(n)))
	elseif verb == "nontraduit" or verb == "untranslated" then
		db.untranslated = not db.untranslated
		return say(db.untranslated and T("untrOn") or T("untrOff"))
	elseif verb == "test" then
		local text, _, why = ns.translate(rest)
		if text then return say("» " .. text:gsub("|", "||")) end
		return say(why and untranslated() or T("nothing"))
	elseif verb ~= "" and verb ~= "help" and verb ~= "aide" and verb ~= "?" then
		refuse("badVerb", shown)
	end
	help()
end

-- ---------------------------------------------------------------- events

local events = CreateFrame("Frame")
local pending
local function soon()
	if pending then return end
	pending = true
	C_Timer.After(2, function()
		pending = nil
		refresh()
	end)
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... ~= ADDON then return end
		PolyglotteDB = PolyglotteDB or {}
		db = PolyglotteDB
		if db.on == nil then db.on = true end
		if db.panel == nil then db.panel = true end
		-- On by default: the player who meets an untranslated line is the one who does not know the
		-- option exists. A group's chat is a few lines a minute, and only foreign lines that failed get one.
		if db.untranslated == nil then db.untranslated = true end
		reader = db.lang or LOCALES[GetLocale()] or "en"
		me = short(UnitName("player"))
		makePanel()
		if not db.welcomed then
			db.welcomed = true
			panel.welcome = true
			say(T("welcome"))
		end
		-- A client in a language the addon does not read (ko, zh, pt, it...) gets English silently otherwise:
		-- said once, also to players who were welcomed by an earlier version.
		if not LOCALES[GetLocale()] and not db.lang and not db.foreignSaid then
			db.foreignSaid = true
			say(T("foreign", GetLocale()))
		end
		refresh()
		-- The word list, one language a second once loaded, rather than all of it on the first message.
		for k, l in ipairs(LANGS) do
			C_Timer.After(1 + k, function() lexiconOf(l) end)
		end
	else
		soon()
	end
end)
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ENTERING_WORLD")

build()
local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
if addFilter then
	for _, e in ipairs({
		"CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
		"CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_SAY", "CHAT_MSG_YELL",
		"CHAT_MSG_CHANNEL",
	}) do
		addFilter(e, filter)
	end
end

-- Taint-free minimap addon menu callbacks declared in Polyglotte.toc.
function Polyglotte_OnAddonCompartmentClick(_, buttonName)
	if not db then return end
	if buttonName == "RightButton" then
		togglePanel()
	else
		setEnabled(not db.on)
	end
end

function Polyglotte_OnAddonCompartmentEnter(_, menuButtonFrame)
	if not GameTooltip then return end
	GameTooltip:SetOwner(menuButtonFrame or UIParent, "ANCHOR_LEFT")
	local state = (not db or db.on) and ("|cff4cff4c" .. T("yes") .. "|r") or ("|cffff5555" .. T("no") .. "|r")
	GameTooltip:AddLine("|cff" .. color() .. "Polyglotte|r  (" .. state .. ")")
	GameTooltip:AddLine(T("compLeft"), 1, 1, 1)
	GameTooltip:AddLine(T("compRight"), 0.85, 0.85, 0.85)
	GameTooltip:Show()
end

function Polyglotte_OnAddonCompartmentLeave()
	if GameTooltip then GameTooltip:Hide() end
end

SLASH_POLYGLOTTE1 = "/trad"
SLASH_POLYGLOTTE2 = "/polyglotte"
SLASH_POLYGLOTTE3 = "/poly"
SlashCmdList.POLYGLOTTE = command
