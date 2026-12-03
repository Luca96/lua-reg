-----------------------------------------------------------------------------------------
-- lua-reg end-to-end regression script (internal; busted only runs *_spec files)
--
-- Exercises every feature of the engine (Reg and Nfa), prints what each call returns and
-- checks it against the expected value. Needs only plain `lua`, no busted; CI runs it on
-- every Lua version. Run it from anywhere:
--
--    lua spec/regression.lua
--
-- Each line shows one of:
--    ok     the check passed
--    FAIL   the check failed: a regression (the script exits with status 1)
--    open   a known issue from the README, still behaving wrongly (does not fail the run)
--    FIXED  a known issue that now behaves correctly: drop its known(...) line, add a
--           check(...) instead, and update the README's known issues
-----------------------------------------------------------------------------------------

-- load the modules relative to this file, so the script runs from any folder
local here = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
package.path = here .. "../src/?.lua;" .. package.path

local Reg = require "luareg"
local Nfa = require "luareg.nfa"

-----------------------------------------------------------------------------------------
-- tiny helpers: render values, compare them, report results
-----------------------------------------------------------------------------------------
local passed, failed, open, fixed = 0, 0, 0, 0

-- compact, deterministic rendering; rawget/next so metamethods never interfere
local function show(v)
   if type(v) == "string" then return (("%q"):format(v):gsub("\\\n", "\\n")) end
   if type(v) ~= "table" then return tostring(v) end

   local parts = {}
   for i = 1, #v do parts[i] = show(rawget(v, i)) end
   return "{" .. table.concat(parts, ", ") .. "}"
end

-- structural equality that ignores metatables (a metatable could overload ==)
local function same(a, b)
   if rawequal(a, b) then return true end
   if type(a) ~= "table" or type(b) ~= "table" then return a == b end

   for k, v in next, a do
      if not same(v, rawget(b, k)) then return false end
   end
   for k in next, b do
      if rawget(a, k) == nil then return false end
   end
   return true
end

local function check(label, got, expected)
   if same(got, expected) then
      passed = passed + 1
      print(("  ok    %-40s %s"):format(label, show(got)))
   else
      failed = failed + 1
      print(("  FAIL  %-40s got %s, expected %s"):format(label, show(got), show(expected)))
   end
end

-- a known issue (README "Known issues"): `expected` is the correct behaviour
local function known(id, label, got, expected)
   if same(got, expected) then
      fixed = fixed + 1
      print(("  FIXED %-40s %s  (%s: update the README and this line)"):format(label, show(got), id))
   else
      open = open + 1
      print(("  open  %-40s got %s, should be %s  (%s)"):format(label, show(got), show(expected), id))
   end
end

local function section(title)
   print("\n== " .. title .. " " .. ("="):rep(math.max(0, 70 - #title)))
end

local function strip_ansi(s)
   return (tostring(s):gsub("\27%[[%d;]*m", ""))
end

-- the words of `words` that `pattern` matches (whole-string match)
local function accepts(pattern, words)
   local r, out = Reg(pattern), {}

   for _, w in ipairs(words) do
      if r:matches(w) then out[#out + 1] = w end
   end
   return out
end

-- the words of `words` that the nfa `m` accepts
local function computes(m, words)
   local out = {}

   for _, w in ipairs(words) do
      if m:compute(w) then out[#out + 1] = w end
   end
   return out
end

-- compile `pattern` under pcall: { true } or { false, <error message without colors> }
local function compiles(pattern)
   local ok, err = pcall(Reg, pattern)
   if ok then return { true } end
   return { false, strip_ansi(err) }
end

-- true when compiling `pattern` (with `flags`, optional) raises an error whose message
-- contains `text`
local function rejects(pattern, text, flags)
   local ok, err = pcall(Reg, pattern, flags)
   return not ok and strip_ansi(err):find(text, 1, true) ~= nil
end

-- run f under pcall: its first result, or "error: <message>"
local function try(f)
   local ok, v = pcall(f)
   if ok then return v end
   return "error: " .. strip_ansi(v):gsub("^.-:%d+: ", "")
end

-- drain an iterator of (s, i) pairs into { {s, i}, ... }, stopping after `limit` steps
local function collect(iter, limit)
   local out = {}

   while #out < limit do
      local s, i = iter()
      if s == nil then return out end
      out[#out + 1] = { s, i }
   end
   out[#out + 1] = "..."  -- the iterator did not stop
   return out
end

-- every word over `alphabet` up to length `n`, shortest first
local function all_words(alphabet, n)
   local words, frontier = { "" }, { "" }

   for _ = 1, n do
      local next_frontier = {}
      for _, w in ipairs(frontier) do
         for c in alphabet:gmatch(".") do
            next_frontier[#next_frontier + 1] = w .. c
            words[#words + 1] = w .. c
         end
      end
      frontier = next_frontier
   end
   return words
end

-----------------------------------------------------------------------------------------
section("library info")
-----------------------------------------------------------------------------------------
print(("        %s %s, by %s"):format(Reg.__INFO, Reg.__VERSION, Reg.__AUTHOR))
check("version",                                Reg.__VERSION, "0.6.0")
-- regression: lua-reg loads no other module (it used to need luatable, which broke CI
-- when luatable 0.9.0 replaced its enhanced tables with wrappers)
check("no luatable loaded",                     package.loaded.luatable, nil)

local r = Reg "a+b"
check("Reg(p) and Reg.new(p) build the same",   { r.input, Reg.new("a+b").input }, { "a+b", "a+b" })
check("r:matches(s) returns (bool, word)",      { r:matches("aab") }, { true, "aab" })
check("...and false on a mismatch",             { r:matches("ba") }, { false, "ba" })
check("matching is whole-string",               accepts("ab", { "ab", "xab", "abx", "a" }), { "ab" })

-----------------------------------------------------------------------------------------
section("characters and character quantifiers")
-----------------------------------------------------------------------------------------
check("abc",                    accepts("abc", { "", "abc", "ab", "abcd", "abd" }), { "abc" })
check("a*b",                    accepts("a*b", { "", "b", "ab", "aaab", "a", "abb" }), { "b", "ab", "aaab" })
check("a*b*",                   accepts("a*b*", { "", "a", "b", "aab", "ba" }), { "", "a", "b", "aab" })
check("ab+c",                   accepts("ab+c", { "ac", "abc", "abbbc", "abcc" }), { "abc", "abbbc" })
check("colou?r",                accepts("colou?r", { "color", "colour", "colouur", "colr" }), { "color", "colour" })
check("a?b?c?",                 accepts("a?b?c?", { "", "a", "ac", "abc", "ca", "aa" }), { "", "a", "ac", "abc" })

-----------------------------------------------------------------------------------------
section("sets and ranges")
-----------------------------------------------------------------------------------------
check("[abc]",                  accepts("[abc]", { "", "a", "c", "d", "ab" }), { "a", "c" })
check("[a-c]",                  accepts("[a-c]", { "a", "b", "c", "d", "A" }), { "a", "b", "c" })
check("[a-zA-Z]+ [0-9]+",       accepts("[a-zA-Z]+ [0-9]+", { "August 19", "June 4", "June", "19 June" }),
                                { "August 19", "June 4" })
check("[0-9a-f]+  (hex)",       accepts("[0-9a-f]+", { "ff", "c0ffee", "beef", "xyz", "" }), { "ff", "c0ffee", "beef" })
check("[a-c-e]  (- after a range)", accepts("[a-c-e]", { "a", "b", "-", "e", "d" }), { "a", "b", "-", "e" })
check("[-a]  (leading -)",      accepts("[-a]", { "-", "a", "b" }), { "-", "a" })
check("[abc]*",                 accepts("[abc]*", { "", "abcba", "abd" }), { "", "abcba" })
check("[abc]+",                 accepts("[abc]+", { "", "a", "cab" }), { "a", "cab" })
check("[abc]?",                 accepts("[abc]?", { "", "a", "ab" }), { "", "a" })
check("[^abc] rejects a, b, c", accepts("[^abc]", { "a", "b", "c" }), {})
-- regressions (P2-10): the complement accepts every other character, also once renumbered
check("[^abc] accepts other chars", accepts("[^abc]", { "d", "z", " ", "a" }), { "d", "z", " " })
check("x[^ab]|y[^ab]  (complement copied)", accepts("x[^ab]|y[^ab]", { "xc", "yc", "xa", "yb" }), { "xc", "yc" })
check("([^ab]c)+",              accepts("([^ab]c)+", { "xc", "xcdc", "ac", "" }), { "xc", "xcdc" })
-- regression (P2-1): an escape inside a set is not part of the set
check("[:]a]  (escaped ] in a set)", accepts("[:]a]", { "]", "a", ":" }), { "]", "a" })
check("[(*)]  (specials are literal in a set)", accepts("[(*)]", { "(", "*", ")", "a" }), { "(", "*", ")" })
-- regressions (P1-1): '%' in a set used to crash string.format
check("[%]  (% inside a set)",   accepts("[%]", { "%", "", "a" }), { "%" })
check("[%a-c]  (% next to a range)", accepts("[%a-c]", { "%", "a", "b", "c", "d", "-" }), { "%", "a", "b", "c" })

-----------------------------------------------------------------------------------------
section("counted quantifiers {n} {n,m} {,m} {n,}")
-----------------------------------------------------------------------------------------
local as = { "", "a", "aa", "aaa", "aaaa", "aaaaa" }
check("[a]{3}",                 accepts("[a]{3}", as), { "aaa" })
check("[a]{2,3}",               accepts("[a]{2,3}", as), { "aa", "aaa" })
check("[a]{2, 4}  (space ok)",  accepts("[a]{2, 4}", as), { "aa", "aaa", "aaaa" })
check("[a]{,2}  (0 to 2)",      accepts("[a]{,2}", as), { "", "a", "aa" })
check("[a]{0,2}",               accepts("[a]{0,2}", as), { "", "a", "aa" })
check("[a]{2,}",                accepts("[a]{2,}", as), { "aa", "aaa", "aaaa", "aaaaa" })
check("[a]{0,}  (same as *)",   accepts("[a]{0,}", as), as)
check("(ab){2}",                accepts("(ab){2}", { "ab", "abab", "ababab" }), { "abab" })
check("(ab){1,2}",              accepts("(ab){1,2}", { "", "ab", "abab", "ababab" }), { "ab", "abab" })
check("(ab){0,1} between x, y", accepts("x(ab){0,1}y", { "xy", "xaby", "xababy" }), { "xy", "xaby" })
check("[ab]{2, 4}(zz){,2}",     accepts("[ab]{2, 4}(zz){,2}", { "abzzzz", "aazz", "abazz", "abbbzz", "ab", "a" }),
                                { "abzzzz", "aazz", "abazz", "abbbzz", "ab" })
-- regression (P0-3): repetitions can't jump into the last copy's looping states
check("(ba*|c){1,2}",           accepts("(ba*|c){1,2}", { "c", "ba", "cc", "baa", "cba", "bac", "ca", "ccc" }),
                                { "c", "ba", "cc", "baa", "cba", "bac" })
-- regression (P2-7): counts apply to single characters too
check("a{2}  (count on a char)", accepts("a{2}", { "aa", "a{2}" }), { "aa" })
check("xa{1,2}y",               accepts("xa{1,2}y", { "xy", "xay", "xaay", "xaaay" }), { "xay", "xaay" })
-- regressions (P2-14): a quantifier over a quantifier collapses into one, and a pattern
-- that accepts "" is repeated without its "" match; the language stays the same
check("(a*){2,3}  (same as a*)",       accepts("(a*){2,3}", as), as)
check("(a+){2,3}  (same as a{2,})",    accepts("(a+){2,3}", as), { "aa", "aaa", "aaaa", "aaaaa" })
check("(a?){2,3}  (same as a{0,3})",   accepts("(a?){2,3}", as), { "", "a", "aa", "aaa" })
check("((a){2,}){0,2}  (not a*)",      accepts("((a){2,}){0,2}", as), { "", "aa", "aaa", "aaaa", "aaaaa" })
check("(a|b*){2,3}  (a's + b-runs <= 3)", accepts("(a|b*){2,3}", { "", "a", "aaa", "aaaa", "bbbb", "abba", "abab" }),
                                       { "", "a", "aaa", "bbbb", "abba" })
-- regressions (P2-14): one unit repeated a range of times is counted: (a|aa) is a{1,2}
check("(a|aa){1,3}  (same as a{1,6})", accepts("(a|aa){1,3}", { "", "a", ("a"):rep(6), ("a"):rep(7) }),
                                       { "a", ("a"):rep(6) })
check("(aa*){1,2}  (same as a+)",      accepts("(aa*){1,2}", as), { "a", "aa", "aaa", "aaaa", "aaaaa" })
check("(ab|abab){1,2}  ((ab){1,4})",   accepts("(ab|abab){1,2}", { "", "ab", "abababab", "ababababab", "aba" }),
                                       { "ab", "abababab" })
check("(ab(ab)*){1,2}  ((ab)+)",       accepts("(ab(ab)*){1,2}", { "", "ab", "ababab", "aba" }), { "ab", "ababab" })
check("((a|aa){1,3})*  (same as a*)",  accepts("((a|aa){1,3})*", as), as)
check("(a|aaa){2}  (2, 4 or 6 a's)",   accepts("(a|aaa){2}", as), { "aa", "aaaa" })

-----------------------------------------------------------------------------------------
section("groups")
-----------------------------------------------------------------------------------------
check("(ab)",                   accepts("(ab)", { "ab", "a", "abab" }), { "ab" })
check("(ab)*",                  accepts("(ab)*", { "", "ab", "abab", "aba" }), { "", "ab", "abab" })
check("(ab)+c",                 accepts("(ab)+c", { "c", "abc", "ababc" }), { "abc", "ababc" })
check("(ab)?",                  accepts("(ab)?", { "", "ab", "abab" }), { "", "ab" })
check("(a)?b",                  accepts("(a)?b", { "", "b", "ab", "aab" }), { "b", "ab" })
check("(00(abc)*00)  (nested)", accepts("(00(abc)*00)", { "0000", "00abc00", "00abcabc00", "00ab00" }),
                                { "0000", "00abc00", "00abcabc00" })
check("a(b(cd)*)+e",            accepts("a(b(cd)*)+e", { "abe", "abcdcde", "abbe", "ae" }), { "abe", "abcdcde", "abbe" })
check("([A-Z]/[0-9]+/[A-Z])+",  accepts("([A-Z]/[0-9]+/[A-Z])+", { "A/1234/A", "Z/00/ZA/1010/A", "A/x/A" }),
                                { "A/1234/A", "Z/00/ZA/1010/A" })
-- regressions (P0-2): ? can't loop through the group's start state
check("(a*b)?",                 accepts("(a*b)?", { "", "b", "aab", "a", "aaa" }), { "", "b", "aab" })
check("((ab)+c)?",              accepts("((ab)+c)?", { "", "abc", "ababc", "ab" }), { "", "abc", "ababc" })
check("(c[ab]+)?",              accepts("(c[ab]+)?", { "", "ca", "cab", "a", "b" }), { "", "ca", "cab" })
-- regression (P2-6): a ')' inside a set does not close the group
check("(a[)]b)  (')' in a set)",  accepts("(a[)]b)", { "a)b", "ab" }), { "a)b" })
-- regressions (P1-3): an empty group matches only ""
check("a()b  (empty group)",     accepts("a()b", { "ab", "", "a" }), { "ab" })
check("()*",                     accepts("()*", { "", "a" }), { "" })
check("(){2}b",                  accepts("(){2}b", { "b", "", "bb" }), { "b" })
check("(a|())  (a or nothing)",  accepts("(a|())", { "", "a", "aa" }), { "", "a" })

-----------------------------------------------------------------------------------------
section("unions")
-----------------------------------------------------------------------------------------
check("(a|b|c)",                accepts("(a|b|c)", { "a", "b", "c", "d", "ab" }), { "a", "b", "c" })
check("x(ab|cd)y",              accepts("x(ab|cd)y", { "xaby", "xcdy", "xy", "xabcdy" }), { "xaby", "xcdy" })
check("(aa|bb)+",               accepts("(aa|bb)+", { "aa", "bb", "bbaabb", "ab", "aab" }), { "aa", "bb", "bbaabb" })
check("([a-z]+|[0-9]+)x",       accepts("([a-z]+|[0-9]+)x", { "abcx", "12x", "a1x" }), { "abcx", "12x" })
check("((a|b)c)+",              accepts("((a|b)c)+", { "ac", "acbc", "bcbcac", "", "acb" }), { "ac", "acbc", "bcbcac" })
check("(a|b){2,3}",             accepts("(a|b){2,3}", { "a", "ab", "bab", "abab" }), { "ab", "bab" })
check("a|b  (top level)",       accepts("a|b", { "a", "b", "aab", "a|b" }), { "a", "b" })
check("ab|cd",                  accepts("ab|cd", { "ab", "cd", "abbcd" }), { "ab", "cd" })
check("x(a)|b",                 accepts("x(a)|b", { "xa", "b", "xab", "xb" }), { "xa", "b" })
check("(a|b)c|d",               accepts("(a|b)c|d", { "ac", "bc", "d", "c", "dc" }), { "ac", "bc", "d" })
-- regressions (P2-3): an alternative may be empty
check("(a|)  (empty alternative)", accepts("(a|)", { "", "a", "a|" }), { "", "a" })
check("(a||b)",                 accepts("(a||b)", { "", "a", "b", "ab" }), { "", "a", "b" })
check("|  (alone: empty or empty)", accepts("|", { "|", "" }), { "" })

-----------------------------------------------------------------------------------------
section("group backreferences \\1 .. \\5")
-----------------------------------------------------------------------------------------
check("(ab)\\1",                accepts("(ab)\1", { "abab", "ab" }), { "abab" })
check("(a)(b)\\2\\1",           accepts("(a)(b)\2\1", { "abba", "abab" }), { "abba" })
-- numbering: one number per '(', from left to right:
-- \1 (ab(123))  \2 (123)  \3 (000)
check("(ab(123))+\\1(000)*\\3\\2",
      accepts("(ab(123))+\1(000)*\3\2", { "ab123ab123000000123", "ab123ab123000123", "ab123ab123123" }),
      { "ab123ab123000000123", "ab123ab123000123" })
check("(a)*\\1  (\\1 is (a), not (a)*)", accepts("(a)*\1", { "", "a", "aa" }), { "a", "aa" })
check("\\1(ab)  (forward reference)", accepts("\1(ab)", { "abab", "ab" }), { "abab" })
check("(a)|b\\1  (with a top-level |)", accepts("(a)|b\1", { "a", "ba", "b" }), { "a", "ba" })
-- a backreference repeats the group's pattern, not the text it matched (README "Limitations")
check("([ab])\\1 matches ab too",       accepts("([ab])\1", { "aa", "ab", "ba", "bb" }), { "aa", "ab", "ba", "bb" })
-- regressions (P1-6): a group inside a set doesn't take a group number
check("[(a)](b)\\1",             accepts("[(a)](b)\1", { "(bb", "abb", "(ba" }), { "(bb", "abb" })
check("(x)[(y)]\\1",             accepts("(x)[(y)]\1", { "xyx", "xyy" }), { "xyx" })
-- regression (P2-4): a backreference can be quantified
check("(a)\\1*  (quantified)",  accepts("(a)\1*", { "a", "aa", "aaa" }), { "a", "aa", "aaa" })

-----------------------------------------------------------------------------------------
section("escapes with ':'")
-----------------------------------------------------------------------------------------
check(":(a:)",                  accepts(":(a:)", { "(a)", "a" }), { "(a)" })
check(":[a:]",                  accepts(":[a:]", { "[a]", "a" }), { "[a]" })
check("a:+ a:* a:?",            { accepts("a:+", { "a+", "aa" }), accepts("a:*", { "a*", "aaa" }), accepts("a:?", { "a?", "a" }) },
                                { { "a+" }, { "a*" }, { "a?" } })
check("[0-9]?[0-9]::[0-9][0-9]", accepts("[0-9]?[0-9]::[0-9][0-9]", { "10:20", "1:00", "1:0", "100:00" }),
                                { "10:20", "1:00" })
check("::(aa|bb|:*:+)+:[abc:]", accepts("::(aa|bb|:*:+)+:[abc:]", { ":aa*+bb[abc]", "aa[abc]" }), { ":aa*+bb[abc]" })
check("x:|?  (escaped |, optional)", accepts("x:|?", { "x", "x|", "x||" }), { "x", "x|" })
-- regression (P2-5): escapes pair up from the left
check(":::*  (escape pairs)",    accepts(":::*", { ":*", "::", ":::" }), { ":*" })
check("every special escaped",   accepts(":(:):[:]:{:}:*:+:?:|::", { "()[]{}*+?|:" }), { "()[]{}*+?|:" })

-----------------------------------------------------------------------------------------
section("searching: find, finder, findall, split")
-----------------------------------------------------------------------------------------
local digits = Reg "[0-9]+"
check("find(\"x12y\")",          { digits:find("x12y") }, { "12", 2 })
check("find(\"12\")",            { digits:find("12") }, { "12", 1 })
check("find without a match",   { digits:find("abc") }, { "", 0 })
check("find(\"\") and find(nil)", { { digits:find("") }, { digits:find(nil) } }, { { "", 0 }, { "", 0 } })
check("find reports empty matches", { Reg("a*"):find("bbb") }, { "", 1 })
check("find(str, init)",         { digits:find("a1b2", 3) }, { "2", 4 })
check("find(str, -init)  (from the end)", { digits:find("a1b2", -3) }, { "1", 2 })
check("find: longest at the leftmost start", { Reg("a|ab"):find("abc") }, { "ab", 1 })
check("finder: the first step", { Reg("a"):finder("bab")() }, { "a", 2 })

local found = digits:findall("a1b22")
check("findall and split return plain lists", { getmetatable(found), getmetatable(digits:split("a1b")) }, {})
check("...that ipairs walks",    (function()
   local out = {}
   for i, s in ipairs(found) do out[i] = s end
   return out
end)(), { "1", "22" })
check("findall(\"12\"), findall(\"abc\")", { digits:findall("12"), digits:findall("abc") }, { { "12" }, {} })
check("split(\"a1b22c\")",       digits:split("a1b22c"), { "a", "b", "c" })
check("split(\"12a\") keeps empty pieces", digits:split("12a"), { "", "a" })
check("split(\"1a22b\", true) drops them", digits:split("1a22b", true), { "a", "b" })
check("split(\"abc\")  (no match)", digits:split("abc"), { "abc" })
check("Reg\", \":split(\"a, b, c\")", Reg(", "):split("a, b, c"), { "a", "b", "c" })

-- regressions (P2-8, P2-9): leftmost matches, in order, with indices into the original string
check("find(\"a1b2\")  (leftmost)",  { digits:find("a1b2") }, { "1", 2 })
check("find(\"7\")  (one char)",     { digits:find("7") }, { "7", 1 })
check("findall(\"a1b22c333\")",      digits:findall("a1b22c333"), { "1", "22", "333" })
check("split(\"1, 2, 3\", true)",    digits:split("1, 2, 3", true), { ", ", ", " })
check("finder(\"ab12cd345ef\")",     collect(digits:finder("ab12cd345ef"), 5), { { "12", 3 }, { "345", 7 } })
-- empty matches follow string.gmatch: none right where the previous match ended
check("findall a* on \"baaac\"",     Reg("a*"):findall("baaac"), { "", "aaa", "" })
check("split a* on \"baaac\"",       Reg("a*"):split("baaac"), { "", "b", "c", "" })
check("finder a* on \"baaac\"",      collect(Reg("a*"):finder("baaac"), 5), { { "", 1 }, { "aaa", 2 }, { "", 6 } })

-----------------------------------------------------------------------------------------
section("multi-byte input")
-----------------------------------------------------------------------------------------
-- byte mode (the default): one byte is one character, so a quantifier or a set reads one
-- byte of "é" (\195\169). These results guard byte mode against the UTF-8 mode's changes
check("byte: café on café",               (Reg("café"):matches("café")), true)
check("byte: (é)+ on éé",                 (Reg("(é)+"):matches("éé")), true)
check("byte: é+ on éé  (repeats \\169)",   accepts("é+", { "éé", "é\169\169" }), { "é\169\169" })
check("byte: [éè] on é, \\195",            accepts("[éè]", { "é", "\195" }), { "\195" })
check("byte: x[^a]y on xéy",              (Reg("x[^a]y"):matches("xéy")), false)
check("byte: :é escapes one byte",        accepts(":é", { "é", "\195" }), { "é" })
check("byte: [^a] find on é",             { Reg("[^a]"):find("é") }, { "\195", 1 })
check("byte: b find on ébé  (byte index)", { Reg("b"):find("ébé") }, { "b", 3 })
check("byte: [^a] findall on éè",         Reg("[^a]"):findall("éè"), { "\195", "\169", "\195", "\168" })
check("byte: b split on ébè",             Reg("b"):split("ébè"), { "é", "è" })
check("byte: a* findall on é",            Reg("a*"):findall("é"), { "", "", "" })

-- UTF-8 mode (Reg(p, "u")): one character is one UTF-8 sequence; indices stay byte indices.
-- "€" is 3 bytes, "😀" 4
local function uaccepts(pattern, words)
   local r, out = Reg(pattern, "u"), {}

   for _, w in ipairs(words) do
      if r:matches(w) then out[#out + 1] = w end
   end
   return out
end

check("utf8: café on café",               uaccepts("café", { "café", "caf\195" }), { "café" })
check("utf8: é+ repeats é",               uaccepts("é+", { "é", "éé", "é\169\169" }), { "é", "éé" })
check("utf8: €{2}😀? ",                    uaccepts("€{2}😀?", { "€€", "€€😀", "€" }), { "€€", "€€😀" })
check("utf8: [éè] on é, è, \\195",         uaccepts("[éè]", { "é", "è", "\195" }), { "é", "è" })
check("utf8: x[^a]y on xéy, x😀y",          uaccepts("x[^a]y", { "xéy", "x😀y", "xay" }), { "xéy", "x😀y" })
check("utf8: :é escapes é",               uaccepts(":é", { "é", "\195" }), { "é" })
check("utf8: (é|éé){2,3} is é{2,6}",       uaccepts("(é|éé){2,3}", { "é", "éé", ("é"):rep(6), ("é"):rep(7) }), { "éé", ("é"):rep(6) })
check("utf8: [^a] find on é",             { Reg("[^a]", "u"):find("é") }, { "é", 1 })
check("utf8: b find on ébé  (byte index)", { Reg("b", "u"):find("ébé") }, { "b", 3 })
check("utf8: find init inside é",         { Reg("[^a]", "u"):find("éè", 2) }, { "è", 3 })
check("utf8: [^a] findall on éè",         Reg("[^a]", "u"):findall("éè"), { "é", "è" })
check("utf8: [^a] finder on aé€",         collect(Reg("[^a]", "u"):finder("aé€"), 5), { { "é", 2 }, { "€", 4 } })
check("utf8: b split on ébè",             Reg("b", "u"):split("ébè"), { "é", "è" })
check("utf8: a* findall on é",            Reg("a*", "u"):findall("é"), { "", "" })
check("utf8: a* split on éaè",            Reg("a*", "u"):split("éaè"), { "", "é", "è", "" })
check("utf8: invalid bytes, one char each", Reg("[^a]", "u"):findall("\255é\195"), { "\255", "é", "\195" })
check("utf8: strict mode rejects them",   try(function() return Reg("[^a]", "us"):findall("é\255") end),
                                          "error: bad argument #1 to 'findall' (invalid UTF-8 at byte 3)")
check("utf8: invalid pattern",            rejects("a\195", "invalid UTF-8 at position 2", "u"), true)
check("utf8: ...in UTF-8 mode only",      (Reg("\255"):matches("\255")), true)
check("utf8: [à-ù] stays an invalid range", rejects("[à-ù]", "Invalid range", "u"), true)
check("utf8: Nfa compute/search by char", { Reg("é+", "u").nfa:compute("éé", true), Reg("é+", "u").nfa:search("aééb", 1, true) }, { true, 2, 5 })

-- flags: letters, or the constants Reg.UTF and Reg.STRICT (Reg.UTF | Reg.STRICT on 5.3+)
local function mode(r) return { r.utf8, r.strict } end
check("flags: default, \"\", 0",           { mode(Reg("a")), mode(Reg("a", "")), mode(Reg("a", 0)) },
                                          { { false, false }, { false, false }, { false, false } })
check("flags: \"u\", \"us\", Reg.new(p, \"su\")", { mode(Reg("a", "u")), mode(Reg("a", "us")), mode(Reg.new("a", "su")) },
                                          { { true, false }, { true, true }, { true, true } })
check("flags: Reg.UTF, Reg.STRICT",       { Reg.UTF, Reg.STRICT }, { 1, 2 })
check("flags: Reg.UTF + Reg.STRICT",      try(function() return mode(Reg("a", Reg.UTF + Reg.STRICT)) end), { true, true })
check("flags: unknown letter",            try(function() return Reg("a", "x") end), "error: bad argument #2 to 'Reg' (unknown flag 'x')")
check("flags: strict without UTF-8",      try(function() return Reg("a", Reg.STRICT) end), "error: bad argument #2 to 'Reg' (strict mode needs UTF-8 mode)")
check("flags: bad number",                try(function() return Reg("a", 4) end), "error: bad argument #2 to 'Reg' (bad flags 4)")
check("flags: bad type",                  try(function() return Reg("a", {}) end), "error: bad argument #2 to 'Reg' (string or number expected, got table)")

-----------------------------------------------------------------------------------------
section("errors")
-----------------------------------------------------------------------------------------
check("[z-a] reversed range",           rejects("[z-a]", "Invalid range"), true)
check("[a-9] range across classes",     rejects("[a-9]", "Invalid range"), true)
check("[!-/] range outside 0-9 A-Z a-z", rejects("[!-/]", "Invalid range"), true)
check("[a]{3,1}  (m < n)",              rejects("[a]{3,1}", "quantifier"), true)
check("[a]{0}",                         rejects("[a]{0}", "quantifier"), true)
check("[a]{,0}",                        rejects("[a]{,0}", "quantifier"), true)
check("[a]{-1,2}  (negative)",          rejects("[a]{-1,2}", "quantifier"), true)
check("[a]{}  (no numbers)",            rejects("[a]{}", "quantifier"), true)
check("(a)\\2  (missing group)",        rejects("(a)\2", "group-backreference"), true)
print("        e.g. Reg \"[a]{3,1}\" raised: " .. compiles("[a]{3,1}")[2]:gsub("^.-:%d+: ", ""))

-- regression (P0-1): a failed compile leaves nothing behind for the next one
pcall(Reg, "(a)\2")
check("the next compile after an error", accepts("(b)\1", { "bb", "ab" }), { "bb" })
pcall(Reg, "(a)(b){2")  -- fails halfway through the parse, after (a) is registered
check("...and after one that failed mid-parse", accepts("(b)\1", { "bb", "ab" }), { "bb" })

-- regression (P3-9): compiling does not create globals
local before = rawget(_G, "nfa")
Reg "(ab|c)+"
check("no global `nfa` after compiling", rawget(_G, "nfa"), before)

-- regressions (P1-2): an unterminated quantifier used to overflow the stack
check("[a]{2  (unterminated)",          rejects("[a]{2", "unterminated quantifier"), true)
check("(a){2  (unterminated)",          rejects("(a){2", "unterminated quantifier"), true)
-- regressions (P1-5): the empty pattern matches only ""
check("Reg \"\"  (empty pattern)",      accepts("", { "", "a" }), { "" })
check("Reg(nil)",                       try(function() return (Reg(nil):matches("")) end), true)
-- regressions (P2-2, P3-2): malformed syntax is an error, not a literal
check("(ab  (unbalanced)",              rejects("(ab", "missing ')'"), true)
check("ab)  (unbalanced)",              rejects("ab)", "unbalanced ')'"), true)
check("[ab  (unbalanced)",              rejects("[ab", "missing ']'"), true)
check("a]  (stray ])",                  rejects("a]", "unbalanced ']'"), true)
check("*a  (nothing to repeat)",        rejects("*a", "nothing to repeat"), true)
check("a**  (stacked quantifiers)",     rejects("a**", "follows another quantifier"), true)
check("a{1,2,3}  (bad count)",          rejects("a{1,2,3}", "bad quantifier"), true)
check("[]  (empty set)",                rejects("[]", "empty set"), true)
check("a:  (trailing escape)",          rejects("a:", "ends with the escape"), true)
check(":a  (escaped letter)",           rejects(":a", "unknown escape"), true)
-- regression (P1-7): a backreference inside its own group used to overflow the stack
check("(a\\1)  (recursive reference)",  rejects("(a\1)", "inside the group it refers to"), true)
check("(a\\2)(b\\1)  (mutual)",          rejects("(a\2)(b\1)", "inside the group it refers to"), true)
-- regressions (P3-1): nil is "", a number becomes a string, other types are errors
check("matches(nil)  (regression P3-1)",  try(function() return (Reg("a"):matches(nil)) end), false)
check("findall(nil), split(nil)",       { #Reg("a"):findall(nil), #Reg("a"):split(nil) }, { 0, 1 })
check("Reg\"1\":matches(1)  (number)",    (Reg("1"):matches(1)), true)
check("Reg(123)  (number pattern)",     (Reg(123):matches("123")), true)
check("matches({})",                    try(function() local _ = Reg("a"):matches({}) end),
                                        "error: bad argument #1 to 'matches' (string expected, got table)")
check("Reg({})",                        try(function() local _ = Reg({}) end),
                                        "error: bad argument #1 to 'Reg' (string expected, got table)")
-- regression (P3-8): plain messages, raised at the caller's line (this file), not in parser.lua
local _, perr = pcall(function() local _ = Reg "*a" end)
check("syntax error has no color codes", tostring(perr):find("", 1, true), nil)
check("...and names this file",         tostring(perr):match("([%w_]+%.lua):%d+:"), "regression.lua")
print("        e.g. " .. tostring(perr))

-----------------------------------------------------------------------------------------
section("the Nfa class")
-----------------------------------------------------------------------------------------
local words = { "", "a", "b", "ab", "ba", "aa", "aaa", "aaaa" }

local function char(c)
   return Nfa { states = 2, edges = { [1] = { [c] = { 2 } } }, accepting = { 2 } }
end

check("Nfa.new() is empty",             { Nfa.new():isEmpty(), Nfa.new().numStates }, { true, 0 })
check("Nfa{...} counts its states",     { char("a"):isEmpty(), char("a").numStates }, { false, 2 })
check("emptyWord() is not empty",       Nfa.emptyWord():isEmpty(), false)
check("states are plain tables",        { getmetatable((char "a" + char "b").edges), getmetatable(char("a"):star().accepting),
                                          getmetatable(char("a"):plus().edges[1]), getmetatable(char("a"):times(1, 3).edges[1].a) },
                                        {})
check("compute(w) returns (bool, w)",   { char("a"):compute("a") }, { true, "a" })
check("char a",                         computes(char "a", words), { "a" })
check("a + b  (union)",                 computes(char "a" + char "b", words), { "a", "b" })
check("a .. b  (concat)",               computes(char "a" .. char "b", words), { "ab" })
check("a:star()",                       computes(char("a"):star(), words), { "", "a", "aa", "aaa", "aaaa" })
check("a:plus()",                       computes(char("a"):plus(), words), { "a", "aa", "aaa", "aaaa" })
check("a:optional()",                   computes(char("a"):optional(), words), { "", "a" })
check("a:times(2, 3)",                  computes(char("a"):times(2, 3), words), { "aa", "aaa" })
check("a:times(0, 2)",                  computes(char("a"):times(0, 2), words), { "", "a", "aa" })
check("a:times(2)  ({2,})",             computes(char("a"):times(2), words), { "aa", "aaa", "aaaa" })
check("(a* + b):nonEmpty()  (no \"\")",  computes((char("a"):star() + char "b"):nonEmpty(), words),
                                        { "a", "b", "aa", "aaa", "aaaa" })
check("emptyWord():nonEmpty()",         computes(Nfa.emptyWord():nonEmpty(), words), {})
check("a*:nonEmpty():times(0, 2)",      computes(char("a"):star():nonEmpty():times(0, 2), words),
                                        computes(char("a"):star():times(2, 2), words))
local m = char "a"
check("m:times() and m:times(1, 1) return m", { rawequal(m:times(), m), rawequal(m:times(1, 1), m) }, { true, true })
check("m + empty returns m",            { rawequal(m + Nfa.new(), m), rawequal(Nfa.new() + m, m) }, { true, true })

local astar = Nfa { states = 1, edges = { [1] = { a = { 1 } } }, accepting = { 1 } }
check("(a*b):optional()  (regression P0-2)", computes((astar .. char "b"):optional(), words), { "", "b", "ab" })

local c = m:copy()
c:addEdge(2, "b", { 2 })
check("copy() is independent",          { computes(m, words), computes(c, words) }, { { "a" }, { "a", "ab" } })
check("acceptingStates(t)",             computes(char("a"):acceptingStates { 1 }, words), { "" })

local ab = (char "a" + char "b") .. char "c"
ab:addEdge(3, Nfa.epsilon, { 7 })
check("addEdge changes one state  (regression P3-6)", computes(ab, { "a", "b", "ac", "bc" }), { "a", "ac", "bc" })

-- regressions (P3-7): Nfa.new copies its tables and counts states despite holes
local given = { [1] = { a = { 2 } } }
local own = Nfa { edges = given, accepting = { 2 } }
own:addEdge(2, "b", { 2 })
check("Nfa{...} leaves the caller's tables alone", { getmetatable(given) == nil, given[2] == nil }, { true, true })
local hole = Nfa { edges = { [2] = { a = { 3 } } }, accepting = { 1 } }   -- accepts only ""
check("an nfa without edges[1] is not empty", { hole:isEmpty(), computes(char "a" + hole, words) }, { false, { "", "a" } })
check("counts a start-only state 5",    Nfa { edges = { [5] = { a = { 1 } } }, accepting = { 1 }, start = 5 }.numStates, 5)

-- regression (P3-10): union, concat, star... keep a start state other than 1
local late = Nfa { edges = { [3] = { a = { 2 } } }, accepting = { 2 }, start = 3 }
check("start = 3: copy, .., +, star",   { computes(late:copy(), words), computes(late .. char "b", words),
                                          computes(char "b" + late, words), computes(late:star(), { "", "a", "aa", "b" }) },
                                        { { "a" }, { "ab" }, { "a", "b" }, { "", "a", "aa" } })

-----------------------------------------------------------------------------------------
section("stress: exhaustive cross-checks against Lua patterns")
-----------------------------------------------------------------------------------------
-- every word over {a,b,c} up to length 6 (1093 words), matched by lua-reg and by an
-- equivalent Lua pattern or predicate; any disagreement is listed
local universe = all_words("abc", 6)

-- true when s splits into a sequence (possibly empty) of the strings in `pieces`
local function splits(s, pieces)
   local ok = { [0] = true }  -- ok[i]: s:sub(1, i) splits

   for i = 1, #s do
      for _, p in ipairs(pieces) do
         if i >= #p and ok[i - #p] and s:sub(i - #p + 1, i) == p then ok[i] = true end
      end
   end
   return ok[#s] == true
end

local oracles = {
   { "a*b+c?",            function(s) return s:match("^a*b+c?$") end },
   { "[ab]*c[bc]+",       function(s) return s:match("^[ab]*c[bc]+$") end },
   { "(a|b)*c",           function(s) return s:match("^[ab]*c$") end },
   { "a|b|c",             function(s) return #s == 1 end },
   { "(ab)*",             function(s) return splits(s, { "ab" }) end },
   { "(ab|c)+",           function(s) return #s > 0 and splits(s, { "ab", "c" }) end },
   { "(a|bc)*b?",         function(s) return splits(s, { "a", "bc" }) or (s:sub(-1) == "b" and splits(s:sub(1, -2), { "a", "bc" })) end },
   { "[abc]{2,4}",        function(s) return #s >= 2 and #s <= 4 end },
   { "[abc]{,3}",         function(s) return #s <= 3 end },
   { "(a|b){0,2}c?",      function(s) return s:match("^[ab]?[ab]?c?$") end },
   { "([ab]c)?a",         function(s) return s == "a" or s:match("^[ab]ca$") end },
   { "((a|b)c){1,2}",     function(s) return s:match("^[ab]c$") or s:match("^[ab]c[ab]c$") end },
   { "(c*a)?b",           function(s) return s == "b" or s:match("^c*ab$") end },
   { "(a[bc]*){2}",       function(s) return s:match("^a[bc]*a[bc]*$") end },
   { "(ba*|c){1,2}",      function(s) return s:match("^ba*$") or s == "c" or s:match("^ba*ba*$") or s:match("^ba*c$") or s:match("^cba*$") or s == "cc" end },
   { "a+(b|c){0,}a",      function(s) return s:match("^a+[bc]*a$") end },
   { "c(a|b)*(ab|ba)",    function(s) return #s >= 3 and s:match("^c[ab]*$") and (s:sub(-2) == "ab" or s:sub(-2) == "ba") end },
   { "a{2,3}",            function(s) return s == "aa" or s == "aaa" end },
   { "[^ab]c",            function(s) return s:match("^[^ab]c$") end },
   { "[^c]*c[^a]+",       function(s) return s:match("^[^c]*c[^a]+$") end },
   { "(a|)b",             function(s) return s == "b" or s == "ab" end },
   { "a(b|c)*",           function(s) return s:match("^a[bc]*$") end },
   { "(a|b|)c{2}",        function(s) return s:match("^[ab]?cc$") end },
   -- P2-14: rewritten repeats (a quantifier over a quantifier, a pattern that accepts "")
   { "(a*){2,3}",         function(s) return s:match("^a*$") end },
   { "(a+){2,3}",         function(s) return s:match("^aa+$") end },
   { "([ab]*){1,4}",      function(s) return s:match("^[ab]*$") end },
   { "((a){2,}){0,2}",    function(s) return s == "" or s:match("^aaa*$") end },
   { "(a|b*){2,3}c",      function(s)
                             local p = s:match("^([ab]*)c$")
                             if not p then return false end
                             local _, a = p:gsub("a", "")
                             local _, runs = p:gsub("b+", "")
                             return a + runs <= 3
                          end },
   -- P2-14: counted units ((a|aa) is a{1,2}, aa* is a+, [ab]|[ba][ab] is [ab]{1,2})
   { "(a|aa){2,3}",       function(s) return s:match("^a+$") and #s >= 2 and #s <= 6 end },
   { "(aa*){1,3}",        function(s) return s:match("^a+$") end },
   { "([ab]|[ba][ab]){1,2}", function(s) return s:match("^[ab]+$") and #s <= 4 end },
   { "(ab|abab){1,2}",    function(s) return #s >= 2 and #s <= 8 and splits(s, { "ab" }) end },
   { "(abc|a|bc){2,3}",   function(s) for n = 2, 3 do local function rec(t, k) if k == 0 then return t == "" end for _, p in ipairs { "abc", "a", "bc" } do if t:sub(1, #p) == p and rec(t:sub(#p + 1), k - 1) then return true end end return false end if rec(s, n) then return true end end return false end },
}

local total = 0
for _, case in ipairs(oracles) do
   local pattern, oracle = case[1], case[2]

   -- byte mode, and UTF-8 mode, which reads ASCII the same way
   for _, flags in ipairs { "", "u" } do
      local reg, wrong = Reg(pattern, flags), {}

      for _, w in ipairs(universe) do
         local expected = oracle(w) and true or false
         if (reg:matches(w)) ~= expected then wrong[#wrong + 1] = w end
         total = total + 1
      end

      local mode = flags == "u" and ", UTF-8 mode" or ""
      check(pattern .. "  (" .. #universe .. " words" .. mode .. ")", wrong, {})
   end
end
print(("        %d matches cross-checked"):format(total))

-----------------------------------------------------------------------------------------
section("stress: size")
-----------------------------------------------------------------------------------------
local long = ("ab"):rep(5000)
check("[ab]+ on 10,000 chars",           (Reg("[ab]+"):matches(long)), true)
check("(ab)+ on 10,000 chars",           (Reg("(ab)+"):matches(long)), true)
check("(ab)+ rejects 10,000 + \"a\"",    (Reg("(ab)+"):matches(long .. "a")), false)
check("(a|b){20} on 20 chars",           accepts("(a|b){20}", { ("ab"):rep(10), ("ab"):rep(10) .. "a", ("a"):rep(19) }),
                                         { ("ab"):rep(10) })
check("[a-z]{1,30}",                     accepts("[a-z]{1,30}", { "x", ("q"):rep(30), ("q"):rep(31), "" }), { "x", ("q"):rep(30) })
check("((a|b){1,5}c){1,5}",              accepts("((a|b){1,5}c){1,5}", { "ac", "ababac", "acbcacbcac", "abababc", "" }),
                                         { "ac", "ababac", "acbcacbcac" })
check("5 nested groups",                 accepts("(((((a)b)c)d)e)+", { "abcde", "abcdeabcde", "abcd" }), { "abcde", "abcdeabcde" })

-- regressions (P2-11): matching loops instead of recursing, searching is one linear pass
local t0 = os.clock()
check("matches on 300,000 chars",        (Reg("[ab]+"):matches(("ab"):rep(150000))), true)
print(("        matches on 300,000 chars: %.2f s"):format(os.clock() - t0))
t0 = os.clock()
check("find a*b in 20,000 a's (no match)", { Reg("a*b"):find(("a"):rep(20000)) }, { "", 0 })
print(("        find on 20,000 chars (worst case for a per-start scan): %.2f s"):format(os.clock() - t0))
t0 = os.clock()
check("findall on 20,000 chars",         #digits:findall(("ab12 "):rep(4000)), 4000)
print(("        findall of 4,000 matches in 20,000 chars: %.2f s"):format(os.clock() - t0))

-- regressions (P2-12): big counts, long sequences and many alternatives compile in linear time
t0 = os.clock()
local big = Reg("[a]{1000}")
check("[a]{1000} on 1000 / 999 a's",     { (big:matches(("a"):rep(1000))), (big:matches(("a"):rep(999))) }, { true, false })
local upto = Reg("[a]{1,1000}")
check("[a]{1,1000} on 1000 / 1001 a's",  { (upto:matches(("a"):rep(1000))), (upto:matches(("a"):rep(1001))) }, { true, false })
check("2,000-char literal",              (Reg(("ab"):rep(1000)):matches(("ab"):rep(1000))), true)
local alts = {}
for i = 1, 500 do alts[i] = "w" .. i end
check("500 alternatives",                accepts(table.concat(alts, "|"), { "w1", "w500", "w501" }), { "w1", "w500" })
print(("        compiling and matching {1000}, {1,1000}, a 2,000-char literal, 500 alternatives: %.2f s"):format(os.clock() - t0))

-- regression (P2-13): a wide {n,m} range matches in time linear in the subject
-- (each step's closure used to span every optional copy left: 1.7 s here)
t0 = os.clock()
check("[a]{1,1000} on 1000 a's, 20 times", (function()
   for _ = 1, 20 do
      if not upto:matches(("a"):rep(1000)) then return false end
   end
   return true
end)(), true)
local secs = os.clock() - t0
check("... in under 1 s",                secs < 1, true)
print(("        matching [a]{1,1000} on 1000 a's: %.1f ms each"):format(secs / 20 * 1000))

-- the most states active before and after each character of word, and the time it took:
-- matching costs that much per character
local function most_active(r, word)
   local states = r.nfa:startStates()
   local most, start = #states, os.clock()

   for i = 1, #word do
      states = r.nfa:step(states, word:sub(i, i))
      most = math.max(most, #states)
   end
   return most, os.clock() - start
end

-- regressions (P2-14): over a pattern that can match "", every copy of {n,m} stayed active
-- (899 of 901 states for (a*){0,300}), and over one unit repeated a range of times each
-- count kept a copy active (1,050 for (a|aa){1,300}); the parser now rewrites these repeats
for _, pattern in ipairs { "(a*){0,300}", "(a|b*){150,300}", "(a|aa){1,300}" } do
   local r, word = Reg(pattern), ("a"):rep(300)
   check(pattern .. " on 300 a's",         (r:matches(word)), true)

   local most, s = most_active(r, word)
   print(("        stepping %s through 300 a's: %.0f ms"):format(pattern, s * 1000))
   check(pattern .. ": at most 10 active states", most <= 10, true)
end

-- known issue (P2-15): a pattern that isn't one unit repeated a range of times keeps one
-- copy active per number of repetitions: different units ((a|b*)), counts with a gap
-- ((a|aaa): 1 or 3, never 2) or a rotated unit (a(ba)*b). The answer is right; the cost is
-- the states active
do
   local r, word = Reg("(a|aaa){1,300}"), ("a"):rep(300)
   check("(a|aaa){1,300} on 300 a's",      (r:matches(word)), true)

   local most, s = most_active(r, word)
   print(("        stepping (a|aaa){1,300} through 300 a's: %.0f ms"):format(s * 1000))
   known("P2-15", "(a|aaa){1,300}: at most 10 active states", most <= 10, true)
end

-----------------------------------------------------------------------------------------
print(("\n%d checks: %d passed, %d failed; known issues: %d open, %d fixed")
   :format(passed + failed, passed, failed, open, fixed))
os.exit(failed == 0 and 0 or 1)
