local Reg = require "luareg"
local h = require "helpers"
local plain = h.plain

-- Multi-byte UTF-8 input. The literals below are UTF-8 in this file: "é" and "è" are two
-- bytes each (\195\169 and \195\168).
describe("multi-byte input", function()
   describe("in byte mode (the default)", function()
      -- one byte is one character: these results guard byte mode against changes made for
      -- the UTF-8 mode

      it("matches a multi-byte literal byte by byte", function()
         h.check("café", { "café" }, { "cafe", "caf\195", "caf" })
         h.check("(é)+", { "é", "éé" }, { "", "\195", "é\169" })
      end)

      it("applies a quantifier to the last byte of a multi-byte character", function()
         h.check("é+", { "é", "é\169", "é\169\169" }, { "éé", "" })
         h.check("é?", { "\195", "é" }, { "", "éé" })
      end)

      it("reads a set of multi-byte characters as a set of bytes", function()
         -- [éè] is the set of the bytes 195, 169 and 168
         h.check("[éè]", { "\195", "\169", "\168" }, { "é", "è", "" })
         h.check("[éè]+", { "é", "éè", "\169\195" }, { "" })
         h.check("[^é]", { "a", "\168" }, { "é", "è", "\195", "\169" })
      end)

      it("reads one byte with a set complement", function()
         h.check("x[^a]y", { "xby", "x\195y" }, { "xéy", "xay" })
         h.check("x[^a]+y", { "xéy", "xéèy" }, { "xay", "xy" })
      end)

      it("escapes a single byte with ':'", function()
         -- ':' takes the next byte, the rest of the character is a literal
         h.check(":é", { "é" }, { "\195", "" })
      end)

      it("finds and splits on byte boundaries, with byte indices", function()
         assert.are.same({ "\195", 1 }, { Reg("[^a]"):find("é") })
         assert.are.same({ "\169", 2 }, { Reg("[^a]"):find("é", 2) })
         assert.are.same({ "b", 3 }, { Reg("b"):find("ébé") })
         assert.are.same({ "é", 2 }, { Reg("é"):find("aéb") })
         assert.are.same({ "\195", "\169", "\195", "\168" }, plain(Reg("[^a]"):findall("éè")))
         assert.are.same({ "é", "è" }, plain(Reg("b"):split("ébè")))
         assert.are.same({ "", "", "" }, plain(Reg("[éè]"):split("é")))
         assert.are.same({ { "\195", 1 }, { "\169", 2 } }, h.collect(Reg("[^a]"):finder("é")))
      end)

      it("steps over empty matches one byte at a time", function()
         -- an empty match at every byte, none at the end of the previous match
         assert.are.same({ "", "", "" }, plain(Reg("a*"):findall("é")))
         assert.are.same({ { "", 1 }, { "", 2 }, { "", 3 } }, h.collect(Reg("a*"):finder("é")))
      end)
   end)

   -- "€" is three bytes (\226\130\172), "😀" four (\240\159\152\128)
   local function U(pattern) return Reg(pattern, "u") end
   local function ucheck(pattern, yes, no) h.check(pattern, yes, no, "u") end

   describe("in UTF-8 mode", function()
      it("matches a multi-byte literal", function()
         ucheck("café", { "café" }, { "cafe", "caf\195", "caf" })
         ucheck("(é)+", { "é", "éé" }, { "", "\195", "é\169" })
         ucheck("a€😀b", { "a€😀b" }, { "a€b", "a😀b" })
      end)

      it("applies a quantifier to the whole character", function()
         ucheck("é+", { "é", "éé", "ééé" }, { "", "é\169", "\195" })
         ucheck("é?", { "", "é" }, { "\195", "éé" })
         ucheck("é*a", { "a", "éa", "ééa" }, { "é", "\169a" })
         ucheck("é{2,3}", { "éé", "ééé" }, { "é", "éééé" })
         ucheck("€{2}😀+", { "€€😀", "€€😀😀" }, { "€😀", "€€" })
      end)

      it("reads a set of multi-byte characters as a set of characters", function()
         ucheck("[éè]", { "é", "è" }, { "\195", "\169", "éè", "" })
         ucheck("[éè]+", { "é", "éèé" }, { "é\169", "" })
         ucheck("[aé€😀]{2}", { "aé", "€😀", "😀a" }, { "a", "é€😀", "\240\159" })
         ucheck("[é-]", { "é", "-" }, { "\195" })
         ucheck("[:é]", { "é" }, { "\195" })
      end)

      it("reads one character with a set complement", function()
         ucheck("x[^a]y", { "xby", "xéy", "x€y", "x😀y" }, { "xay", "xééy", "xy" })
         ucheck("[^é]", { "a", "è", "€" }, { "é", "", "aa" })
         ucheck("[^é]+", { "aè€" }, { "aé", "é" })
      end)

      it("escapes a whole character with ':'", function()
         ucheck(":é", { "é" }, { "\195", "" })
         ucheck(":€+", { "€", "€€" }, { "" })
      end)

      it("counts repeated units of multi-byte characters P2-14", function()
         -- the repeat analysis keys units by their characters: (é|éé) is é{1,2}
         ucheck("(é|éé){2,3}", { "éé", "éééééé" }, { "é", "ééééééé" })
         ucheck("([éè]|[èé]){1,2}", { "é", "èé" }, { "", "ééé" })
         ucheck("(é|è){1,2}", { "è", "éè" }, { "éèé" })
      end)

      it("matches ASCII patterns as byte mode does", function()
         for _, case in ipairs {
            { "a+b", { "ab", "aab" }, { "b", "aba" } },
            { "[^ab]c", { "cc", "dc" }, { "ac", "c" } },
            { "(ab|c){2}", { "abc", "cc" }, { "ab" } },
         } do
            h.check(case[1], case[2], case[3])
            ucheck(case[1], case[2], case[3])
         end
      end)

      it("finds and splits on character boundaries, with byte indices", function()
         assert.are.same({ "é", 1 }, { U("[^a]"):find("é") })
         assert.are.same({ "b", 3 }, { U("b"):find("ébé") })
         assert.are.same({ "€", 4 }, { U("[^a]"):find("aa€") })
         assert.are.same({ "é", "è" }, plain(U("[^a]"):findall("éè")))
         assert.are.same({ "é", "è" }, plain(U("b"):split("ébè")))
         assert.are.same({ "a", "b", "c" }, plain(U("é"):split("aébéc")))
         assert.are.same({ { "é", 2 }, { "€", 4 } }, h.collect(U("[^a]"):finder("aé€")))
         assert.are.same({ "éé", 2 }, { U("é+"):find("aééb") })
      end)

      it("starts find at the next character when init is inside one", function()
         assert.are.same({ "è", 3 }, { U("[^a]"):find("éè", 2) })
         assert.are.same({ "è", 3 }, { U("[^a]"):find("éè", 3) })
         assert.are.same({ "", 3 }, { U("x*"):find("é", 2) })
         assert.are.same({ "", 0 }, { U("[^a]"):find("éè", -1) })  -- byte 4, inside è
         assert.are.same({ "è", 3 }, { U("[^a]"):find("éè", -2) })
         assert.are.same({ "😀", 2 }, { U("[^a]"):find("a😀", 2) })
         assert.are.same({ "", 0 }, { U("[^a]"):find("a😀", 3) })
      end)

      it("steps over empty matches one character at a time", function()
         assert.are.same({ "", "" }, plain(U("a*"):findall("é")))
         assert.are.same({ { "", 1 }, { "", 3 } }, h.collect(U("a*"):finder("é")))
         assert.are.same({ "", "a", "" }, plain(U("a*"):findall("éaè")))
         assert.are.same({ "", "é", "è", "" }, plain(U("a*"):split("éaè")))
         assert.are.same({ "", "", "" }, plain(U("x*"):findall("€😀")))
      end)

      it("counts each invalid byte of the subject as a character of its own", function()
         -- lenient by default: a lone byte, a truncated sequence, an overlong encoding
         -- and a surrogate are one character per byte
         assert.are.same({ "\255", "é", "\195" }, plain(U("[^a]"):findall("\255é\195")))
         ucheck("[^a]{2}", { "\226\130", "\192\128", "\255\255" }, { "€", "\255" })
         ucheck("[^a]{3}", { "\237\160\128", "\195b\169" }, { "€" })
         ucheck("x[^a]y", { "x\195y", "x\128y" }, { "x\195\169\169y" })
         ucheck("é+", { "é" }, { "é\169" })
         assert.are.same({ "a", 1 }, { U("a"):find("a\255") })
         assert.are.same({ "\169", 3 }, { U("[^a]"):find("é\169", 2) })
      end)

      it("raises an error on invalid UTF-8 in the subject in strict mode", function()
         local r = Reg("[^a]", "us")
         assert.is_true((r:matches("é€")))
         assert.are.same({ "é", 1 }, { r:find("é") })

         local cases = {
            { function() local _ = r:matches("\255") end,       "bad argument #1 to 'matches' (invalid UTF-8 at byte 1)" },
            { function() local _ = r:find("aé\195") end,        "bad argument #1 to 'find' (invalid UTF-8 at byte 4)" },
            { function() local _ = r:finder("é\128") end,      "bad argument #1 to 'finder' (invalid UTF-8 at byte 3)" },
            { function() local _ = r:findall("\192\128") end,  "bad argument #1 to 'findall' (invalid UTF-8 at byte 1)" },
            { function() local _ = r:split("a\237\160\128") end, "bad argument #1 to 'split' (invalid UTF-8 at byte 2)" },
            -- the whole subject is checked, also past the first match
            { function() local _ = Reg("a", "us"):find("a\255") end, "bad argument #1 to 'find' (invalid UTF-8 at byte 2)" },
         }

         for _, case in ipairs(cases) do
            local ok, err = pcall(case[1])
            assert.is_false(ok)
            assert.matches(case[2], tostring(err), 1, true)
            assert.matches("utf8_spec%.lua:%d+: ", tostring(err))
         end
      end)

      it("rejects invalid UTF-8 in the pattern", function()
         for _, case in ipairs {
            { "\255", 1 }, { "a\195", 2 }, { "[a\195]", 3 }, { "a:\128", 3 }, { "\192\128", 1 },
         } do
            local ok, err = pcall(Reg, case[1], "u")
            assert.is_false(ok)
            assert.matches(("invalid UTF-8 at position %d"):format(case[2]), tostring(err), 1, true)
         end

         -- byte mode accepts any byte
         assert.is_true((Reg("\255"):matches("\255")))
      end)

      it("keeps ranges to 0-9, A-Z and a-z", function()
         for _, pattern in ipairs { "[à-ù]", "[a-é]", "[é-z]" } do
            local ok, err = pcall(Reg, pattern, "u")
            assert.is_false(ok)
            assert.matches("Invalid range", tostring(err), 1, true)
         end

         ucheck("[a-cé]", { "a", "c", "é" }, { "d", "\195" })
      end)

      it("steps the nfa one character at a time with compute and search", function()
         local m = U("é+").nfa
         assert.is_true((m:compute("éé", true)))
         assert.is_false((m:compute("éé")))  -- byte mode reads "\195", which has no edge
         assert.are.same({ 2, 5 }, { m:search("aééb", 1, true) })
         assert.are.same({ 4, 5 }, { m:search("aééb", 3, true) })
      end)
   end)

   describe("flags", function()
      it("default to byte mode", function()
         for _, flags in ipairs { false, "", 0 } do
            local r = Reg("é+", flags or nil)
            assert.is_false(r.utf8)
            assert.is_false(r.strict)
            assert.is_false((r:matches("éé")))
         end
      end)

      it("select UTF-8 and strict mode with letters", function()
         local u, us, su = Reg("é+", "u"), Reg("é+", "us"), Reg.new("é+", "su")
         assert.are.same({ true, false }, { u.utf8, u.strict })
         assert.are.same({ true, true }, { us.utf8, us.strict })
         assert.are.same({ true, true }, { su.utf8, su.strict })
         assert.is_true((u:matches("éé")))
         assert.is_true((su:matches("éé")))
      end)

      it("select UTF-8 and strict mode with the constants Reg.UTF and Reg.STRICT", function()
         assert.are.equal(1, Reg.UTF)
         assert.are.equal(2, Reg.STRICT)

         local u, us = Reg("é+", Reg.UTF), Reg.new("é+", Reg.UTF + Reg.STRICT)
         assert.are.same({ true, false }, { u.utf8, u.strict })
         assert.are.same({ true, true }, { us.utf8, us.strict })
         assert.is_true((us:matches("éé")))
      end)

      it("combine with | on Lua 5.3 and later", function()
         -- compiled at run time: '|' is a syntax error on Lua 5.1, 5.2 and LuaJIT
         local bor = (loadstring or load)("local a, b = ... return a | b")

         if not bor then
            return  -- nothing to check: the | operator needs Lua 5.3 or later
         end

         local r = Reg("é+", bor(Reg.UTF, Reg.STRICT))
         assert.are.same({ true, true }, { r.utf8, r.strict })
      end)

      it("reject bad flags at the caller's line", function()
         local cases = {
            { function() local _ = Reg("a", "x") end,             "bad argument #2 to 'Reg' (unknown flag 'x')" },
            { function() local _ = Reg("a", "uU") end,            "bad argument #2 to 'Reg' (unknown flag 'U')" },
            { function() local _ = Reg("a", "s") end,             "bad argument #2 to 'Reg' (strict mode needs UTF-8 mode)" },
            { function() local _ = Reg("a", Reg.STRICT) end,      "bad argument #2 to 'Reg' (strict mode needs UTF-8 mode)" },
            { function() local _ = Reg("a", Reg.UTF + Reg.UTF) end, "bad argument #2 to 'Reg' (strict mode needs UTF-8 mode)" },
            { function() local _ = Reg("a", 4) end,               "bad argument #2 to 'Reg' (bad flags 4)" },
            { function() local _ = Reg("a", -1) end,              "bad argument #2 to 'Reg' (bad flags -1)" },
            { function() local _ = Reg("a", 1.5) end,             "bad argument #2 to 'Reg' (bad flags 1.5)" },
            { function() local _ = Reg("a", {}) end,              "bad argument #2 to 'Reg' (string or number expected, got table)" },
            { function() local _ = Reg.new("a", true) end,        "bad argument #2 to 'Reg' (string or number expected, got boolean)" },
         }

         for _, case in ipairs(cases) do
            local ok, err = pcall(case[1])
            assert.is_false(ok)
            assert.matches(case[2], tostring(err), 1, true)
            assert.matches("utf8_spec%.lua:%d+: ", tostring(err))
         end
      end)
   end)
end)

describe("luareg.utf8", function()
   -- loaded in each test, so a missing module fails these tests and not the whole file
   local function U8() return require "luareg.utf8" end

   it("len: the byte length of a valid character", function()
      for _, case in ipairs {
         { "a", 1 }, { "\127", 1 }, { "\0", 1 },
         { "\194\128", 2 }, { "é", 2 }, { "\223\191", 2 },
         { "\224\160\128", 3 }, { "€", 3 }, { "\237\159\191", 3 }, { "\238\128\128", 3 },
         { "\240\144\128\128", 4 }, { "😀", 4 }, { "\244\143\191\191", 4 },
      } do
         assert.are.same({ case[2], true }, { U8().len(case[1], 1) }, ("%q"):format(case[1]))
      end

      assert.are.same({ 2, true }, { U8().len("aé", 2) })
      assert.are.same({ 3, true }, { U8().len("aé€", 4) })
   end)

   it("len: 1, false for a byte that doesn't start a valid character", function()
      for _, s in ipairs {
         "\128", "\191",                  -- continuation bytes
         "\192\128", "\193\191",          -- overlong 2-byte forms
         "\195", "\195a", "\226\130",     -- truncated
         "\224\128\128", "\224\159\191",  -- overlong 3-byte forms
         "\237\160\128", "\237\191\191",  -- surrogates
         "\240\128\128\128", "\240\143\191\191",  -- overlong 4-byte forms
         "\244\144\128\128",              -- above U+10FFFF
         "\245\128\128\128", "\255", "\254",
      } do
         assert.are.same({ 1, false }, { U8().len(s, 1) }, ("%q"):format(s))
      end
   end)

   it("check: the position of the first invalid byte, or nil", function()
      assert.is_nil(U8().check(""))
      assert.is_nil(U8().check("aé€😀"))
      assert.are.equal(4, U8().check("aé\255"))
      assert.are.equal(1, U8().check("\195"))
      assert.are.equal(2, U8().check("a\237\160\128"))
      assert.are.equal(4, U8().check("€\128"))
   end)

   it("boundary: the first character start at or after i", function()
      local s = "aé€"  -- a: 1, é: 2-3, €: 4-6

      for i, expected in ipairs { 1, 2, 4, 4, 7, 7, 7 } do
         assert.are.equal(expected, U8().boundary(s, i), "i = " .. i)
      end

      -- an invalid byte is a character of its own
      assert.are.equal(2, U8().boundary("\128\128", 2))
      assert.are.equal(3, U8().boundary("é\169", 3))
      assert.are.equal(2, U8().boundary("\195a", 2))
      assert.are.equal(5, U8().boundary("😀", 2))
      assert.are.equal(5, U8().boundary("😀", 4))
   end)
end)
