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
end)
