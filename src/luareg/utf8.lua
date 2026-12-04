-------------------------------------------------------------------------------
--[[ ~
MIT License

Copyright (c) 2026 Luca Anzalone

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
--]]
-------------------------------------------------------------------------------
-- UTF-8 decoding for the UTF-8 mode: where each character starts and ends.
-- Plain Lua (the utf8 library only exists from Lua 5.3 on). A character is a valid
-- UTF-8 sequence (RFC 3629: no overlong forms, no surrogates, nothing above
-- U+10FFFF); a byte that doesn't start one is a character of its own, one byte long.
-------------------------------------------------------------------------------
local byte = string.byte
local find = string.find
-------------------------------------------------------------------------------
local Utf8 = {}
-------------------------------------------------------------------------------
local function len(s, i)
-- the byte length of the character at index i of s, and whether it is valid UTF-8:
-- 1, false for a byte that doesn't start a valid sequence. 0, false past the end.
   local c = byte(s, i)

   if c == nil then
      return 0, false
   elseif c < 0x80 then
      return 1, true
   elseif c < 0xC2 or c > 0xF4 then
      -- a continuation byte, an overlong 2-byte lead (C0, C1), or no lead at all
      return 1, false
   end

   local c2 = byte(s, i + 1)

   if c2 == nil or c2 < 0x80 or c2 > 0xBF then
      return 1, false
   elseif c < 0xE0 then
      return 2, true
   end

   -- the second byte's range is narrower after some leads: E0 (overlong), ED
   -- (surrogates), F0 (overlong) and F4 (above U+10FFFF)
   if (c == 0xE0 and c2 < 0xA0) or (c == 0xED and c2 > 0x9F)
      or (c == 0xF0 and c2 < 0x90) or (c == 0xF4 and c2 > 0x8F) then
      return 1, false
   end

   local c3 = byte(s, i + 2)

   if c3 == nil or c3 < 0x80 or c3 > 0xBF then
      return 1, false
   elseif c < 0xF0 then
      return 3, true
   end

   local c4 = byte(s, i + 3)

   if c4 == nil or c4 < 0x80 or c4 > 0xBF then
      return 1, false
   end

   return 4, true
end

Utf8.len = len

function Utf8.check(s)
-- the index of the first byte of s that doesn't start a valid character, or nil
-- when s is valid UTF-8. ASCII runs are skipped with one string.find.
   local i = 1

   while true do
      i = find(s, "[\128-\255]", i)

      if i == nil then
         return nil
      end

      local l, ok = len(s, i)

      if not ok then
         return i
      end

      i = i + l
   end
end

function Utf8.boundary(s, i)
-- the index of the first character that starts at i or later (i itself when it starts
-- one, or when it is past the end). Only continuation bytes (80-BF) can be inside a
-- character, and a character is at most 4 bytes long: look back at most 3 bytes for
-- the byte that starts the character, then check whether it covers i.
   local c = byte(s, i)

   if c == nil or c < 0x80 or c >= 0xC0 then
      return i
   end

   for p = i - 1, i - 3, -1 do
      if p < 1 then
         return i
      end

      c = byte(s, p)

      if c < 0x80 or c >= 0xC0 then
         local stop = p + len(s, p)
         return stop > i and stop or i
      end
   end

   return i  -- a stray continuation byte: a character of its own
end
-------------------------------------------------------------------------------
return Utf8
-------------------------------------------------------------------------------
