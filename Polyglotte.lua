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
local UNKNOWN_SHARE = 0.25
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
	s = s:gsub("\194[\171\187]", '"'):gsub("\194\191", "?"):gsub("\194\161", "!"):gsub("\194\160", " ")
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
				own[l][f.key] = true
				local first = f.words[1]
				index[first] = index[first] or {}
				table.insert(index[first], { words = f.words, key = f.key, entry = entry, lang = l })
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

-- The language a message is written in, by its words: each counts for every language that has it, a word
-- several share less. nil when none stands out.
local function languageOf(toks)
	local score = {}
	for _, t in ipairs(toks) do
		local w = t.norm
		if not neutral[w] and not w:match("^%d+$") then
			local has, n = {}, 0
			for _, l in ipairs(LANGS) do
				if own[l][w] or lexiconOf(l)[w] then has[#has + 1] = l n = n + 1 end
			end
			for _, l in ipairs(has) do score[l] = (score[l] or 0) + 1 / n end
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
local function lexiconAt(toks, i, l, most)
	local list = lexiconOf(l)
	for n = math.min(most or 3, #toks - i + 1), 1, -1 do
		local parts = {}
		for k = i, i + n - 1 do parts[#parts + 1] = toks[k].norm end
		local words = list[table.concat(parts, " ")]
		if words then return words, n end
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
	local words, unknown, link = 0, 0, false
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
	while i <= #toks do
		local found, size = longest(toks, i)
		local t = toks[i]
		-- An item's or a quest's name between brackets is a name, not words to understand.
		if t.sep:find("%[[^%]]*$") then link = true elseif t.sep:find("%]") then link = false end
		-- A sentence's word that is only a coincidence ("si" in a French line) reads as the line's language.
		if found and size == 1 and src and not own[to][found[1].key] and coincidence(found[1].key, found)
			and lexiconAt(toks, i, src) then
			found = nil
		end
		local lex, lexSize
		-- A capital inside a sentence is a name ("Tom", a player), German nouns and "I" aside: kept as it is,
		-- neither understood nor unknown.
		local name = i > 1 and src ~= "de" and t.text ~= "I" and not shouted and not t.sep:find("[%.!%?]")
			and (t.text:find("^[A-Z]") or t.text:find("^\195[\128-\158]") or t.text:find("^\208[\128-\175]"))
		if not found and src and not link and not name then lex, lexSize = lexiconAt(toks, i, src, most(i)) end
		if not found and name and src then
			out[#out + 1] = t.sep .. t.text
			i = i + 1
		elseif lex then
			words = words + lexSize
			local text = wordIn(lex, to)
			local original = {}
			for k = i, i + lexSize - 1 do original[#original + 1] = (k == i and "" or toks[k].sep) .. toks[k].text end
			local key = {}
			for k = i, i + lexSize - 1 do key[#key + 1] = toks[k].norm end
			if text == "-" then
				-- A word the reader's language goes without (an article in Russian): understood, left out.
				from[src] = (from[src] or 0) + 1
			elseif text and fold(text):gsub("[^%w\128-\255]+", " "):gsub("^ ", ""):gsub(" $", "") ~= table.concat(key, " ") then
				out[#out + 1] = t.sep .. text
				changed = true
				from[src] = (from[src] or 0) + 1
			else
				out[#out + 1] = t.sep .. table.concat(original)
				-- No word for the reader: still a word of a language the reader may not know.
				if not text then unknown = unknown + lexSize end
			end
			i = i + lexSize
		elseif not found then
			out[#out + 1] = t.sep .. t.text
			if not link and not t.norm:match("^%d+$") then
				words = words + 1
				if not (commonOf[to] and commonOf[to][t.norm]) then unknown = unknown + 1 end
			end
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
				out[#out + 1] = t.sep .. inline(entry, text, i == 1)
				changed = true
				for _, f in ipairs(found) do
					if f.lang ~= "all" then from[f.lang] = (from[f.lang] or 0) + 1 end
				end
			else
				out[#out + 1] = t.sep .. table.concat(original)
			end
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
local function L(en, fr) return reader == "fr" and fr or en end
local function color() return (db and db.color) or COLOR end
local function say(text) print("|cff" .. color() .. "Polyglotte|r " .. text) end
-- The game's own grey (a poor item's, 9d9d9d: 7.7:1 on the chat's black) for a line that says only why
-- nothing was translated: read when looked for, never mistaken for a translation.
local GREY = "9d9d9d"
local function untranslated() return L("(not translated: too many unknown words)", "(non traduit : trop de mots inconnus)") end
-- "» Kevin : " in French, "» Kevin: " in the other languages.
local function byline(name) return "» " .. name .. L(": ", " : ") end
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
	if not channel then return say(L("you are not in a group.", "tu n'es pas en groupe.")) end
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
		return say(L("chat is locked during this fight.", "le chat est verrouillé pendant ce combat."))
	end
	-- The namespaced call where the client has it, the old global otherwise.
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G["SendChatMessage"]
	-- Once, in the player's own chat frame only: the click did something, and this is what the group read.
	if send and pcall(send, entry.say.en, channel) then
		say(L("Sent: ", "Envoyé : ") .. entry.say.en)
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

local function visible()
	if not db.panel then return false end
	return panel and (panel.welcome or (IsInGroup and IsInGroup()) or inInstance())
end

local function refresh()
	if not panel then return end
	if visible() then
		panel:Show()
	else
		panel:Hide()
	end
end

local function makePanel()
	local quick = {}
	for _, e in ipairs(ns.WORDS) do
		if e.q then quick[#quick + 1] = e end
	end
	table.sort(quick, function(a, b) return a.q < b.q end)
	local rows = math.ceil(#quick / 2)
	local f = CreateFrame("Frame", "PolyglottePanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(262, 52 + rows * 25)
	if db.pos then
		f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
	else
		f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 80)
	end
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
		local r, g, b = tonumber(color():sub(1, 2), 16) / 255, tonumber(color():sub(3, 4), 16) / 255, tonumber(color():sub(5, 6), 16) / 255
		f:SetBackdropBorderColor(r, g, b, 1)
	end

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("|cff" .. color() .. "Polyglotte|r")
	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("LEFT", title, "RIGHT", 8, 0)
	hint:SetText(L("sends in English", "envoie en anglais"))

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	close:SetScript("OnClick", function()
		db.panel = false
		f.welcome = nil
		refresh()
		say(L("panel hidden. /trad panel brings it back.", "panneau masqué. /trad panneau pour le rouvrir."))
	end)

	for n, e in ipairs(quick) do
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(119, 22)
		local col, row = (n - 1) % 2, math.floor((n - 1) / 2)
		b:SetPoint("TOPLEFT", 10 + col * 123, -32 - row * 25)
		b:SetText(e.say[reader] or e.say.en)
		local fs = b:GetFontString()
		if fs and GameFontHighlightSmall then fs:SetFontObject(GameFontHighlightSmall) end
		b:SetScript("OnClick", function() ns.send(e.id) end)
		b:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:AddLine(L("Sends to the group:", "Envoie au groupe :"))
			GameTooltip:AddLine(e.say.en, 1, 1, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	end
	panel = f
	return f
end

-- ---------------------------------------------------------------- commands

local function help()
	say(L("translates the dungeon group's words into your language: ", "traduit les mots du groupe de donjon dans ta langue : ")
		.. NAMES[reader] .. (db.on and "" or L(" (off)", " (désactivé)")))
	print("  /trad on | off")
	print(L("  /trad panel: show or hide the panel", "  /trad panneau : afficher ou masquer le panneau"))
	print(L("  /trad lang fr | en | de | es | ru | auto", "  /trad langue fr | en | de | es | ru | auto"))
	print(L("  /trad color RRGGBB (now ", "  /trad couleur RRGGBB (actuelle ") .. "|cff" .. color() .. color() .. "|r)")
	print(L("  /trad untranslated: say when a line in another language could not be translated (now ",
		"  /trad nontraduit : signaler une ligne dans une autre langue qui n'a pas pu être traduite (actuellement ")
		.. (db.untranslated and L("on", "activé") or L("off", "désactivé")) .. ")")
	print(L("  /trad test <text>: what Polyglotte shows for it", "  /trad test <texte> : ce que Polyglotte en affiche"))
end

local function command(msg)
	msg = (msg or ""):gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
	local verb, rest = msg:match("^(%S*)%s*(.-)$")
	verb = fold(verb or "")
	if verb == "on" or verb == "off" then
		db.on = verb == "on"
		return say(db.on and L("on.", "activé.") or L("off.", "désactivé."))
	elseif verb == "panneau" or verb == "panel" then
		if not panel then makePanel() end
		-- On, but hidden out of a group: the command shows it now rather than turning it off (the
		-- first /trad panel said "panel hidden" and showed nothing).
		if db.panel and not panel:IsShown() then
			panel.welcome = true
			refresh()
			return say(L("panel shown.", "panneau affiché."))
		end
		db.panel = not db.panel
		panel.welcome = db.panel or nil
		refresh()
		return say(db.panel and L("panel shown.", "panneau affiché.") or L("panel hidden.", "panneau masqué."))
	elseif verb == "langue" or verb == "lang" or verb == "language" then
		local want = fold(rest)
		if want == "auto" then
			db.lang = nil
		elseif NAMES[want] then
			db.lang = want
		else
			return help()
		end
		reader = db.lang or LOCALES[GetLocale()] or "en"
		return say(NAMES[reader])
	elseif verb == "couleur" or verb == "color" or verb == "colour" then
		local hex = rest:match("^#?(%x%x%x%x%x%x)$")
		if not hex then return help() end
		db.color = hex:lower()
		return say(L("this colour.", "cette couleur."))
	elseif verb == "nontraduit" or verb == "untranslated" then
		db.untranslated = not db.untranslated
		return say(db.untranslated
			and L("lines that could not be translated are said, in grey.", "les lignes non traduites sont signalées, en gris.")
			or L("lines that could not be translated stay silent.", "les lignes non traduites ne sont plus signalées."))
	elseif verb == "test" then
		local text, _, why = ns.translate(rest)
		if text then return say("» " .. text:gsub("|", "||")) end
		return say(why and untranslated() or L("nothing to translate.", "rien à traduire."))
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
			say(L("is on: the dungeon group's words show in your language, in this colour. /trad for the options.",
				"est actif : les mots du groupe de donjon s'affichent dans ta langue, dans cette couleur. /trad pour les options."))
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

SLASH_POLYGLOTTE1 = "/trad"
SLASH_POLYGLOTTE2 = "/polyglotte"
SlashCmdList.POLYGLOTTE = command
