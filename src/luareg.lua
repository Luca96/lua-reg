-------------------------------------------------------------------------------
-- lua-reg: Regular Expression Engine for Lua
-------------------------------------------------------------------------------
--[[
MIT License

Copyright (c) 2018 Luca Anzalone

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
local Parser = require "luareg.parser"
local Utf8   = require "luareg.utf8"
-------------------------------------------------------------------------------
local setmetatable = setmetatable
local format = string.format
local sub    = string.sub
local floor  = math.floor
local char_len = Utf8.len
local type   = type
local error  = error
local pcall  = pcall
local tonumber = tonumber
local tostring = tostring
local getmetatable = getmetatable
-------------------------------------------------------------------------------
-- CLASS
-------------------------------------------------------------------------------
local Reg = {
    __VERSION = "0.7.0",
    __INFO    = "Regular Expression Engine for Lua",
    __AUTHOR  = "Luca Anzalone",

    -- flags for Reg(pattern, flags), combined with | (Lua 5.3+) or +
    UTF    = 1,  -- UTF-8 mode: a character is a UTF-8 sequence, not a byte (letter "u")
    STRICT = 2,  -- with UTF: invalid UTF-8 in a subject is an error (letter "s")
}

local mt  = { __index = Reg }
-------------------------------------------------------------------------------
-- private functions
-------------------------------------------------------------------------------
local function subject(str, fname, level)
-- the string argument of a method: nil is "", a number becomes its string (like
-- Lua's string functions); anything else is an error at the caller's line
-- (level 3 = the caller of the function that calls subject, as a plain call)
   local t = type(str)

   if t == "string" then
      return str
   elseif str == nil then
      return ""
   elseif t == "number" then
      return tostring(str)
   end

   error(format("bad argument #1 to '%s' (string expected, got %s)", fname, t), level or 3)
end

local function subject_of(self, str, fname)
-- the string argument of a method (see subject). In strict mode, invalid UTF-8
-- anywhere in it is an error, so a result never depends on where the bad byte is.
-- Level 3 = the caller of the method that calls subject_of, as a plain call
   str = subject(str, fname, 4)

   if self.strict then
      local bad = Utf8.check(str)

      if bad then
         error(format("bad argument #1 to '%s' (invalid UTF-8 at byte %d)", fname, bad), 3)
      end
   end

   return str
end

local function bad_flags(message)
-- level 5: 1 = bad_flags, 2 = parse_flags, 3 = build, 4 = Reg.new or Reg(...), 5 = the
-- line that compiled the regex (all plain calls, not tail calls)
   error("bad argument #2 to 'Reg' (" .. message .. ")", 5)
end

local function parse_flags(flags)
-- the flags of Reg(pattern, flags): nil, a string of letters ("u", "s") or a number made
-- of Reg.UTF and Reg.STRICT. Returns utf8, strict. Decoded without bit operators, which
-- Lua 5.1, 5.2 and LuaJIT don't have
   local t = type(flags)
   local utf8, strict = false, false

   if t == "string" then
      for i = 1, #flags do
         local c = sub(flags, i, i)

         if c == "u" then
            utf8 = true
         elseif c == "s" then
            strict = true
         else
            bad_flags(format("unknown flag '%s'", c))
         end
      end

   elseif t == "number" then
      -- a non-negative integer with no bits but UTF and STRICT (NaN fails every test)
      if not (flags >= 0 and flags <= Reg.UTF + Reg.STRICT and flags % 1 == 0) then
         bad_flags("bad flags " .. tostring(flags))
      end

      utf8   = floor(flags / Reg.UTF) % 2 == 1
      strict = floor(flags / Reg.STRICT) % 2 == 1

   elseif flags ~= nil then
      bad_flags(format("string or number expected, got %s", t))
   end

   if strict and not utf8 then
      bad_flags("strict mode needs UTF-8 mode")
   end

   return utf8, strict
end

local function build(input, flags)
-- parse and compile a regex. A syntax error is re-raised as a plain message at
-- level 3: 1 = build, 2 = Reg.new or Reg(...), 3 = the line that compiled the
-- regex. Both call build as a plain call (not a tail call), so the level holds on
-- every Lua version. Any other error is an internal bug and is re-raised as is.
   input = subject(input, "Reg", 4)
   local utf8, strict = parse_flags(flags)

   local ok, result = pcall(function()
      local parser = Parser.new(input, utf8)
      parser:parse()
      return { parser = parser, nfa = parser:compile() }
   end)

   if not ok then
      if getmetatable(result) == Parser.SyntaxError then
         error(result.message, 3)
      end

      error(result, 0)
   end

   local self = setmetatable(result, mt)
   self.input  = input
   self.utf8   = utf8
   self.strict = strict

   return self
end
-------------------------------------------------------------------------------
-- Constructors
-------------------------------------------------------------------------------
function Reg.new(input, flags)
-- parse and compile the given regex (a string; nil is the empty pattern). flags: nil
-- (byte mode), or "u" / Reg.UTF for UTF-8 mode, "us" / Reg.UTF + Reg.STRICT for strict
-- UTF-8 mode
   local self = build(input, flags)
   return self
end
-------------------------------------------------------------------------------
-- Methods
-------------------------------------------------------------------------------
function Reg:matches(str)
-- returns true if the given string matches the regex (also returns the string)
   str = subject_of(self, str, "matches")
   return self.nfa:compute(str, self.utf8)
end

function Reg:find(str, init)
-- the leftmost-longest match at index init (default 1) or later: returns the
-- matched substring and its start index, or "", 0 without a match.
-- An empty match is a match too: Reg"a*":find"bbb" returns "", 1.
-- As in string.find, a negative init counts from the end of str. In UTF-8 mode an init
-- inside a character moves on to the next character.
   str = subject_of(self, str, "find")

   if init == nil then
      init = 1
   else
      local n = tonumber(init)

      if n == nil then
         error(format("bad argument #2 to 'find' (number expected, got %s)", type(init)), 2)
      end

      init = n
   end

   if init < 0 then
      init = #str + init + 1
   end

   if init < 1 then
      init = 1
   elseif init > #str + 1 then
      return "", 0
   end

   if self.utf8 then
      init = Utf8.boundary(str, init)
   end

   local i, j = self.nfa:search(str, init, self.utf8)

   if i == nil then
      return "", 0
   end

   return str:sub(i, j), i
end

local function each_match(self, str)
-- iterator over the successive matches in str: (substring, start, end).
-- Same rule as Lua 5.4's string.gmatch: after a match the search goes on where it
-- ended, and an empty match is not allowed right where the previous match ended
-- (so "a*" on "baaac" gives "", "aaa", "" at 1, 2 and 6). In UTF-8 mode, the search
-- moves on by one character after an empty match.
   local nfa  = self.nfa
   local utf8 = self.utf8
   local n    = #str
   local init = 1
   local last = nil  -- the index right after the previous match

   local function after(i)
      -- the index of the character after the one at i (i + 1 past the end)
      local len = utf8 and char_len(str, i) or 1
      return i + (len > 0 and len or 1)
   end

   return function()
      while init <= n + 1 do
         local i, j = nfa:search(str, init, utf8)

         if i == nil then
            init = n + 2
            return nil
         end

         if j < i and i == last then
            -- empty match where the previous match ended: skip it
            init = after(i)
         else
            init = j >= i and j + 1 or after(i)
            last = j + 1
            return sub(str, i, j), i, j
         end
      end
   end
end

function Reg:finder(str)
-- return an iterator over every match: each step returns the matched substring
-- and its start index in str
   str = subject_of(self, str, "finder")
   local next_match = each_match(self, str)

   return function()
      local s, i = next_match()
      return s, i
   end
end

function Reg:findall(str)
-- returns a list (a plain table) of the substrings that match the regex, in order
   str = subject_of(self, str, "findall")
   local list, n = {}, 0

   for s in each_match(self, str) do
      n = n + 1
      list[n] = s
   end

   return list
end

function Reg:split(str, remove_empty)
-- returns the list (a plain table) of the pieces of str between the matches of the
-- regex; with remove_empty, the empty pieces are left out
   str = subject_of(self, str, "split")
   local list, n = {}, 0
   local from = 1

   local function add(piece)
      if not (remove_empty and piece == "") then
         n = n + 1
         list[n] = piece
      end
   end

   for _, i, j in each_match(self, str) do
      add(str:sub(from, i - 1))
      from = j + 1
   end

   -- add the last substring after the last match
   add(str:sub(from))

   return list
end
-------------------------------------------------------------------------------
return setmetatable(Reg, {
   __call = function(t, input, flags)
      local self = build(input, flags)  -- not a tail call: see build
      return self
   end,
})
-------------------------------------------------------------------------------