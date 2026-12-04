# Lua-Reg 0.7.0
[![test](https://github.com/Luca96/lua-reg/actions/workflows/test.yml/badge.svg)](https://github.com/Luca96/lua-reg/actions/workflows/test.yml)

A Regular Expression Engine for Lua: patterns are compiled to an NFA and matched in time linear
in the length of the string.

Lua-Reg is still before 1.0, so its API may change between minor versions (each change is listed
in the changelog). It runs on Lua 5.1, 5.2, 5.3, 5.4 and LuaJIT 2.1: CI runs the test suite on
each of them.

## Changes
View the `changelog` for more info about changes. Coming from an older version? See
[Upgrading from 0.6](#upgrading-from-06), [Upgrading from 0.5](#upgrading-from-05) and
[Upgrading from 0.04](#upgrading-from-004).

## Installation
With [LuaRocks](https://luarocks.org):

```
luarocks install lua-reg
```

lua-reg is pure Lua and has no dependencies. Then `require "luareg"` (the modules are
`luareg`, `luareg.parser`, `luareg.nfa` and `luareg.utf8`). `luarocks install --dev lua-reg` installs the
latest `master` instead.

From a clone of the repository, `luarocks make rockspecs/lua-reg-scm-1.rockspec` installs the
checked-out code the same way. Without LuaRocks, add the repo's `src` folder to `package.path`
(`src/?.lua`): `require "luareg"` loads `src/luareg.lua`, which loads its parts `luareg.parser`,
`luareg.nfa` and `luareg.utf8` from `src/luareg/`.

## Running the tests
The test suite uses [busted](https://lunarmodules.github.io/busted/) (`luarocks install busted`).
From the repository root:

```
busted                                # whole suite
busted --exclude-tags=knownbug        # skip tests tagged #knownbug (tests of open known issues)
busted --tags=perf                    # only the performance tests (#perf)
busted --exclude-tags=knownbug,perf   # skip those too, e.g. on a busy machine
```

The `#perf` tests compare speed and memory against a baseline measured in the same run (for
example a repeat the parser rewrites against the same pattern written as one count), with a
wide margin, so they don't depend on how fast the machine is.

Or let LuaRocks fetch busted and run the suite: `luarocks test rockspecs/lua-reg-scm-1.rockspec`
(it skips `#knownbug` tests).

`lua spec/regression.lua` (from any folder, no busted needed) is an end-to-end regression script:
it exercises every feature, checks each result and exits with status 1 if anything failed
(known issues are listed as `open` without failing the run).

CI runs busted and the regression script on every push and pull request, on Lua 5.1, 5.2, 5.3,
5.4 and LuaJIT 2.1. Pushing a `vX.Y.Z` tag runs the same checks, then publishes the rock to
LuaRocks and creates a GitHub Release from the changelog.

## Working features:
Each feature links to its section of the [Tutorial](#tutorial).
- [quantifiers](#quantifiers) on characters, sets, groups and backreferences:
  `*, +, ?, {n}, {n, m}, {,n}, {n,}` (`{,n}` and `{0,n}` allow zero to n repetitions, `{0,}` is
  the same as `*`)
- [sets](#sets-and-ranges): `[abc], [abc]+, [abc]*, [abc]?`; inside a set only `]`, `:`, a
  leading `^` and a `-` between two characters are special, so `[(*)]` is the set of `(`, `*`
  and `)`
- [set complement](#sets-and-ranges): `[^abc]` (any character except a, b and c)
- [ranges](#sets-and-ranges): `[0-9], [a-zA-Z]`
- [groups](#groups-and-alternatives): `(abc[0-9]abc)`, groups inside groups: `(00(abc)*00)`, the
  empty group `()`
- [group backreferences](#backreferences) `\1` to `\5`: groups are numbered by their `(` from
  left to right (see *Limitations* for what a backreference matches)
- [unions of expressions](#groups-and-alternatives): `A|B`, `(A|B|C)`; an alternative may be
  empty: `(a|)` is "a or nothing"
- [escape a special character](#escaping-special-characters) with `:`. The special characters
  are `( ) [ ] { } * + ? | :`; only punctuation can be escaped (`:a` and `:5` are errors,
  reserved for future classes like `:d`)
- [strict syntax](#errors): a malformed pattern raises an error that names the position, e.g.
  unbalanced brackets, a quantifier with nothing to repeat (`*a`) or after another one (`a**`), a
  bad count (`a{1,2,3}`), an empty set `[]` or a trailing `:`
- [searching](#searching) with `find`, `finder`, `findall` and `split`: leftmost-longest
  matches, found in one pass over the string (time linear in its length)
- [arguments work like Lua's string functions](#errors): a `nil` subject is `""`, a number is
  turned into a string, and any other type raises a *bad argument* error. Errors, syntax errors
  included, are plain messages that point at the line that called lua-reg
- [UTF-8 mode](#utf-8-mode): `Reg(pattern, "u")` reads the pattern and the subjects one UTF-8
  character at a time (byte mode is the default), so `é+`, `[éè]` and `[^a]` read whole
  characters:
  - indices stay byte indices, as in `string.find`; a `find` init inside a character moves on
    to the next character;
  - a subject byte that isn't valid UTF-8 counts as one character. Strict mode, `"us"`, raises
    an error instead; invalid UTF-8 in the pattern is always a syntax error;
  - the flags are also constants: `Reg.UTF` (`"u"`) and `Reg.STRICT` (`"s"`). Combine them with
    `Reg.UTF | Reg.STRICT` on Lua 5.3+, or `Reg.UTF + Reg.STRICT` on every version

## Tutorial
Every example starts from `local Reg = require "luareg"`. A line that ends in `--> value` shows
what the expression on it returns: type it into the interactive interpreter (`lua -i`; Lua 5.3+
prints the result, on 5.1 and 5.2 prefix it with `=`) or wrap it in `print(...)`.

### Matching a whole string
`Reg(pattern)` compiles a pattern once. `r:matches(s)` is true when the **whole** of `s`
matches, and also returns `s`. To look for a match inside a longer string, see
[Searching](#searching).

```lua
local r = Reg "[a-zA-Z]+ [0-9]+"
r:matches "August 19"     --> true, "August 19"
r:matches "June 4"        --> true
r:matches "June"          --> false
r:matches "June 4th"      --> false   -- "th" is left over
```

### Quantifiers
A quantifier repeats the character, set or group before it: `*` (0 or more), `+` (1 or more),
`?` (0 or 1), `{n}` (exactly n), `{n,m}` (n to m), `{,m}` (0 to m) and `{n,}` (n or more).

```lua
Reg"colou?r":matches "color"      --> true
Reg"colou?r":matches "colour"     --> true
Reg"ab*c":matches "abbbc"         --> true
Reg"ab+c":matches "ac"            --> false

local r = Reg "[ab]{2,4}(zz){,2}"
r:matches "ab"            --> true
r:matches "abbbzz"        --> true
r:matches "aazzzz"        --> true
r:matches "a"             --> false   -- at least 2 of [ab]
r:matches "ababa"         --> false   -- at most 4
r:matches "abzzzzzz"      --> false   -- at most 2 zz
```

### Sets and ranges
A set `[...]` matches one of its characters; `[^...]` matches any one character that isn't
listed. A range `x-y` must stay inside `0-9`, `A-Z` or `a-z`. Inside a set only `]`, `:`, a
leading `^` and a `-` between two characters are special.

```lua
local hex = Reg "[0-9a-fA-F]+"
hex:matches "ff00C0"      --> true
hex:matches "0xff"        --> false

Reg"[^abc]":matches "d"   --> true
Reg"[^abc]":matches "a"   --> false
Reg"[(*)]+":matches "(*)" --> true    -- ( * ) are plain characters in a set
Reg"[a-]+":matches "a-a"  --> true    -- so is a '-' at either end
```

### Groups and alternatives
Parentheses group a pattern, so a quantifier applies to all of it; `|` separates alternatives.
An alternative may be empty: `(a|)` is "a or nothing".

```lua
local plates = Reg "([A-Z]/[0-9]+/[A-Z])+"
plates:matches "A/1234/A"           --> true
plates:matches "Z/00/ZA/1010/A"     --> true

local r = Reg "00(abc)*00"
r:matches "0000"          --> true
r:matches "00abcabc00"    --> true

local r = Reg "(aa|bb)+"
r:matches "bbaabb"        --> true
r:matches "aab"           --> false

Reg"colo(u|)r":matches "color"      --> true
```

### Backreferences
`\1` to `\5` (in a Lua string, `"\1"` is the byte 1) repeat the pattern of a group. Groups are
numbered by their `(` from left to right. A backreference repeats the group's **pattern**, not
the text it matched (see [Limitations](#limitations)).

```lua
-- \1 is (ab(123)), \2 is (123), \3 is (000)
local r = Reg "(ab(123))+\1(000)*\3\2"
r:matches "ab123ab123000000123"     --> true

Reg"([ab])\1":matches "aa"          --> true
Reg"([ab])\1":matches "ab"          --> true    -- the pattern again, not the same text
```

### Escaping special characters
The escape character is `:` (not `\`, which Lua strings already use). The special characters
are `( ) [ ] { } * + ? | :`, so `::` is a literal `:`. Only punctuation can be escaped.

```lua
local time = Reg "[0-9]?[0-9]::[0-9][0-9]"
time:matches "10:20"      --> true
time:matches "1:00"       --> true
time:matches "1000"       --> false

Reg"1:+1":matches "1+1"   --> true
Reg"::(aa|bb|:*:+)+:[abc:]":matches ":aa*+bb[abc]"    --> true
```

### Searching
`find`, `finder`, `findall` and `split` look for leftmost-longest matches anywhere in a string,
in one pass over it. Indices are like `string.find`'s, and an empty match counts as a match.

```lua
local digits = Reg "[0-9]+"
local input = "123, 456, 1000, 1900"

-- find(s, init): the first match at init (default 1) or later, and its start index
digits:find(input)          --> "123", 1
digits:find(input, 4)       --> "456", 6
digits:find(input, -4)      --> "1900", 17    -- a negative init counts from the end
digits:find "no digits"     --> "", 0         -- no match
Reg"a*":find "bbb"          --> "", 1         -- an empty match

-- findall: a list of the matches; split: a list of the pieces between them
digits:findall(input)       --> { "123", "456", "1000", "1900" }
Reg", ":split(input)        --> { "123", "456", "1000", "1900" }
digits:split(input)         --> { "", ", ", ", ", ", ", "" }
digits:split(input, true)   --> { ", ", ", ", ", " }   -- true drops the empty pieces

-- finder: an iterator over the matches and their start indices
for s, i in digits:finder(input) do
   print(s, i)    -- 123 1, then 456 6, 1000 11 and 1900 17
end
```

`findall` and `split` return plain Lua lists. For list methods, wrap one with
[lua-table](https://github.com/Luca96/lua-table):
`require("luatable").wrap(digits:findall(input)):map(tonumber)`.

### UTF-8 mode
By default one byte is one character, so a multi-byte UTF-8 character counts as several. With
the flag `"u"`, the pattern and the subjects are read one UTF-8 character at a time. Indices
stay byte indices, and a byte that isn't valid UTF-8 counts as one character. Strict mode,
`"us"`, raises an error instead. The flags are also constants, `Reg.UTF` and `Reg.STRICT`:
combine them with `Reg.UTF | Reg.STRICT` on Lua 5.3+, or `+` on every version.

```lua
local r = Reg("[éè]+ caf[^e]", "u")
r:matches "éè café"                          --> true
Reg("[éè]+ caf[^e]"):matches "éè café"       --> false   -- byte mode: [^e] reads half of é

Reg("é+", "u"):matches "éé"                  --> true
Reg("[^a]", "u"):find "aé"                   --> "é", 2
Reg("[^a]", "u"):findall "é€😀"              --> { "é", "€", "😀" }
Reg("[^a]", "u"):matches "\255"              --> true    -- an invalid byte

local strict = Reg("[^a]+", Reg.UTF + Reg.STRICT)    -- the same as "us"
strict:matches "é€"                          --> true
strict:matches "a\255"                       --> error: invalid UTF-8 at byte 2
```

### Errors
A malformed pattern raises an error that names the position; a bad argument raises a *bad
argument* error, as Lua's string functions do. Both are plain messages that point at the line
that called lua-reg: catch them with `pcall`. Like in Lua's string functions, a `nil` subject is
`""` and a number becomes a string.

```lua
Reg "a**"                 --> error: quantifier '*' follows another quantifier at position 3 in a**
Reg "(ab"                 --> error: unbalanced '(': missing ')' at position 1 in (ab
Reg "[z-a]"               --> error: Invalid range z-a
Reg("a", "x")             --> error: bad argument #2 to 'Reg' (unknown flag 'x')
Reg"a":matches {}         --> error: bad argument #1 to 'matches' (string expected, got table)

Reg"1":matches(1)         --> true
Reg"a*":matches(nil)      --> true
pcall(Reg, "a**")         --> false
```

## Limitations
- **Backreferences are subroutine-style: they repeat the group's pattern, not the text it
  matched.** `([ab])\1` matches `ab` as well as `aa` (like PCRE's `(?1)`; text backreferences
  need a backtracking engine). A backreference refers to the group without its quantifier
  (`(a)*\1` means `a*a`), can point forward (`\1(ab)`), and can't be inside the group it refers
  to (`(a\1)` is an error: that would be recursion). Only `\1` to `\5` exist.
- **Ranges must stay inside one class:** `0-9`, `A-Z` or `a-z`. `[!-/]` is an error, so list such
  characters one by one.
- **Empty matches in searches** follow Lua 5.4's `string.gmatch`: `find` reports them
  (`Reg"a*":find"bbb"` returns `"", 1`), and `findall`/`finder`/`split` skip an empty match right
  where the previous match ended (`Reg"a*":findall"baaac"` gives `"", "aaa", ""`).
- **Byte mode is the default**: without the `"u"` flag one byte is one character, so a
  multi-byte UTF-8 character counts as several (`Reg"é+"` repeats only the last byte of `é`,
  `Reg"[éè]"` is a set of three bytes). Use `Reg(pattern, "u")` for UTF-8 text.
- In UTF-8 mode, ranges stay within `0-9`, `A-Z` and `a-z`: `[à-ù]` is an error (see
  *Roadmap*).

## Upgrading from 0.6
0.7.0 adds the UTF-8 mode; byte mode, the default, returns the same results (details in the
changelog):
- **`Reg(pattern, flags)` reads its second argument as flags** (it used to be ignored): call
  `Reg(p)` with one argument. `Reg(p, 1)` is UTF-8 mode, and a second argument that isn't a
  string or a number raises an error, so watch for helpers that pass extra arguments, like a
  `map` that also passes the index.
- **`luareg.parser`'s set nodes** hold their characters as a list, not a string.

## Upgrading from 0.5
0.6.0 drops the dependency on lua-table (details in the changelog):
- **`findall` and `split` return plain lists**: iterate with `ipairs` or `#`, or wrap the result
  with `require("luatable").wrap(...)` to keep calling `:eachi`, `:map`, ... on it.
- **`Nfa` structures are plain tables**: `edges`, its lists and `accepting` have no methods.

## Upgrading from 0.04
0.5.0 changes how some patterns and searches behave (details in the changelog):
- **Group numbers** follow the `(` from left to right, and a quantified group counts once:
  renumber `\1` .. `\5` in patterns written for 0.04.
- **Malformed patterns raise errors** instead of being matched literally: escape literal
  brackets, quantifiers and `|` with `:`, and write a literal `]` as `:]`.
- **Escaped letters and digits** (`:a`, `:5`) are errors; only punctuation can be escaped.
- **`{,n}`** allows 0 to n repetitions (it was 1 to n): write `{1,n}` for the old meaning.
- **Empty matches are reported**: `find` returns `"", 1` for `Reg"a*":find"bbb"` (it was `"", 0`),
  and `findall`, `finder` and `split` include empty matches. Test for a match with
  `i > 0`, as before.
- **A negative `init`** in `find(str, init)` counts from the end of the string.
- **Modules:** `require "luareg"` is unchanged, but `require "nfa"` is now
  `require "luareg.nfa"`.

## Known issues
Each issue has an ID (P0 urgent … P3 low; IDs are never reused) and a `#knownbug` test in
`spec/` whose name contains the ID: `busted --filter="P2%-15"` runs it (the filter is a Lua
pattern, so escape the `-`).

### P2: performance
- **P2-15: A wide `{n,m}` range over a pattern that isn't one unit repeated a range of times
  matches slowly.** `{n,m}` is built from m copies of the repeated pattern. When that pattern is
  one unit repeated a range of times with no count left out (`(a|aa)` is `a{1,2}`, `aa*` is
  `a+`), the parser counts the unit instead (P2-14, in the changelog). Otherwise each way of
  splitting the subject into repetitions keeps its own copy active, up to one copy per character
  read:
  - different units: `(a|b*){1,300}` on 300 b's (899 states active, about 100 ms), since a run
    of b's is one repetition or many; `(a*b*){0,300}` on a's;
  - counts with a gap: `(a|aaa){1,300}` on 300 a's (900 states active, about 100 ms), one or
    three a's per repetition but never two;
  - a unit written rotated: `(a(ba)*b){1,300}` on `abab…` (747 states active), which is `(ab)+`
    written as `a`, `(ba)*`, `b`.

  Results are correct. Workaround: write the repeated pattern as one unit with a range of
  counts (`(ab)+` for `a(ba)*b`), or use a smaller range.

## Roadmap
- fix the open known issue **P2-15**: a wide `{n,m}` range over a pattern that isn't one unit
  repeated a range of times is slow (see [Known issues](#known-issues)). A candidate: while
  matching, of two copies of the pattern in the same state, both at or above the minimum count,
  keep only the lower one, since it accepts everything the higher one does;
- automata whose size doesn't depend on `{n,m}` bounds ("virtual copies": a copy's edges are
  built when matching first reaches it), so that `[a-z]{1,100000}` compiles at once;
- regex features: the `.` wildcard (an nfa `default` edge, as `[^...]` uses), anchors (`^`, `$`),
  and `:d`-style classes (escaped letters are already reserved for them);
- ranges over any code points in UTF-8 mode (`[à-ù]`, `[一-龥]`), without one edge per
  character of the range (sets list every character today, so a wide range would be ~20k edges).
