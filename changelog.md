# Lua-Reg Changelog

## (0.7.0) 04/12/2026
A UTF-8 mode: `Reg(pattern, "u")` reads one UTF-8 character at a time instead of one byte.
Byte mode stays the default, with the same results. Also a README Tutorial.

### Breaking changes
- **`Reg(pattern, flags)` reads its second argument as flags.** It used to be ignored. Code
  that passed one by accident now behaves differently: `Reg(p, 1)` (for example from a `map`
  helper that also passes the index) is UTF-8 mode, and `Reg(p, true)` or a table raises
  `bad argument #2 to 'Reg'`. Call `Reg(p)` with one argument for byte mode.
- **A set node of the syntax tree** (`luareg.parser`) holds its characters as a list
  (`chars = { "a", "b" }`) instead of a string, since a character can be several bytes.
  `Parser.new(input, utf8)` takes the mode.

### New
- **UTF-8 mode: `Reg(pattern, "u")`.** The pattern and the subjects are read one UTF-8
  character at a time instead of one byte at a time, so a quantifier repeats a whole character
  (`Reg("é+", "u")` matches `"éé"`), a set holds characters (`[éè]` matches `"é"`), `[^a]` reads
  one character, and `find`, `finder`, `findall` and `split` never stop inside a character.
  Byte mode stays the default, with the same results as before.
  - Indices stay byte indices, as in `string.find`; a `find` init inside a character moves on to
    the next character.
  - A subject byte that doesn't start a valid UTF-8 sequence (RFC 3629) counts as one character.
    Strict mode, `"us"`, raises `bad argument #1 to '<method>' (invalid UTF-8 at byte N)` instead,
    for any invalid byte in the subject.
  - Invalid UTF-8 in the pattern is a syntax error. Ranges stay within `0-9`, `A-Z` and `a-z`.
- **Flags as constants: `Reg.UTF` and `Reg.STRICT`**, the same as `"u"` and `"s"`. Combine them
  with `Reg.UTF | Reg.STRICT` on Lua 5.3+, or `Reg.UTF + Reg.STRICT` on every version. A bad flag
  (unknown letter, strict without UTF-8, any other number or type) raises
  `bad argument #2 to 'Reg'` at the caller's line. A Reg records its mode in `r.utf8` and
  `r.strict`.
- **`Nfa:compute(word, utf8)` and `Nfa:search(str, init, utf8)`** step one UTF-8 character at a
  time when `utf8` is true.
- **`luareg.utf8`**, the decoder the UTF-8 mode uses: `len(s, i)`, `check(s)` and
  `boundary(s, i)`, in plain Lua (Lua 5.1, 5.2 and LuaJIT have no `utf8` library).

### Tests and docs
- `spec/utf8_spec.lua` pins byte mode's results on multi-byte input and tests the UTF-8 mode,
  its flags and `luareg.utf8`; a `#perf` test checks that UTF-8 mode searches about as fast as
  byte mode. `spec/regression.lua` has a "multi-byte input" section, and its Lua-pattern stress
  oracles also run in UTF-8 mode.
- **README: the Examples are now a Tutorial**, split into sections (matching a whole string,
  quantifiers, sets and ranges, groups and alternatives, backreferences, escaping, searching,
  UTF-8 mode, errors). Each example shows what it returns (`--> true`), and each item of
  *Working features* links to its section. The Installation section lists `luareg.utf8`, and
  *Upgrading from 0.6* covers the breaking changes.

## (0.6.0) 29/11/2026
lua-reg no longer depends on lua-table: `findall` and `split` return plain lists. Also the P2-14
fix (wide `{n,m}` ranges), and releases are now published by CI.

### Breaking changes
- **No dependency on luatable.** lua-reg is pure Lua with no other module: the rockspecs only
  require `lua >= 5.1, < 5.5`, and `require "luareg"` loads nothing else. luatable 0.9.0 replaced
  its "enhanced" tables with wrappers, which broke lua-reg's internals on every Lua version.
- **`findall` and `split` return plain lists** (no metatable) instead of luatable enhanced
  tables, so they work the same on every Lua version: `for _, s in ipairs(reg:findall(s))`.
  Code that called methods on the result (`reg:split(s):eachi(print)`) can wrap it with
  luatable itself: `require("luatable").wrap(reg:split(s))`.
- **`Nfa` keeps its states in plain tables**: `edges`, its edge lists and `accepting` have no
  metatable (no `:append`, `:eachi`, ...). `Nfa:acceptingStates(t)` copies `t` instead of adopting
  it, as `Nfa.new` already did.

### New
- **`Nfa:nonEmpty()`** builds an nfa for L(m) without the empty word. A new start state takes,
  on each character, the moves of m's start closure, so every run reads a character before it
  can accept.

### Fixed
- **P2-14: a wide `{n,m}` range no longer keeps a copy active per repetition when the repeated
  pattern can match `""` or is one unit repeated a range of times.** `(a*){0,300}` on 300 a's
  takes ~2 ms instead of ~130 ms, `(a|b*){150,300}` ~1 ms instead of ~90 ms, and `(a|aa){1,300}`
  ~2 ms instead of ~90 ms (2 states active instead of 1,050). A short or failing subject is cheap
  again: `(a|b*){1,300}` used to have 1,200 states active before reading anything. The parser now
  rewrites these repeats into equivalent ones, with the same `matches`, `find`, `findall` and
  `split` results:
  - one unit repeated a range of times is counted. The parser works out what a pattern
    repeats: `(a|aa)` is `a` 1 to 2 times, `aa*` is `a` once or more, `ab|abab` is `(ab)` 1 to
    2 times, `ab(ab)*` is `(ab)` once or more. When no count is left out, `{n,m}` of it becomes
    one count of the unit: `(a|aa){1,300}` is `a{1,600}`, `(aa*){1,300}` is `a+`. This covers a
    quantifier over a quantifier (`(X*){n,m}` is `X*`, `(X+){n,m}` is `X{n,}`, `(X?){n,m}` is
    `X{0,m}`, `(a{1,2}){1,300}` is `a{1,600}`) and `*`, `+`, `?` too (`((a|aa){1,300})*` is
    `a*`). Units are compared up to groups, the order of alternatives and the order of a set's
    characters. Counts with a gap are left as they are: in `(a|aaa){1,300}` a repetition is one
    or three a's, never two;
  - any other pattern L that accepts `""` is repeated without its empty match: `L{n,}` is `L*`
    and `L{n,m}` is `(L - {""}){0,m}`, built with `Nfa:nonEmpty()`.

  Matching no longer slows down with the range. The analysis runs once per pattern element when
  compiling (about 1–4% of the build time of big patterns) and keeps nothing afterwards; a
  counted repeat builds a smaller nfa (`a{1,600}`: 1,200 states instead of 2,100), and a repeat
  of a pattern that accepts `""` can take up to about twice as long to build. `Nfa:times` itself
  is unchanged.
- **Works with any luatable version installed**: the CI run of `master` failed on every Lua
  version once luatable 0.9.0 was out (`nfa.lua:118: attempt to call a nil value (method
  'map')`). With plain tables, compiling also takes about half the time and allocates about a
  third less (e.g. `[a]{1,1000}`: 6 ms instead of 14 ms); match results, and the nfas built, are
  the same.

### Tests and docs
- **Release automation.** Pushing a `vX.Y.Z` tag runs the test matrix, uploads the rockspec to
  LuaRocks and creates a GitHub Release with this changelog's section as notes
  (`.github/workflows/release.yml`, checked locally with `bash .github/scripts/release-meta.sh
  vX.Y.Z`). The scm rock (`luarocks install --dev lua-reg`) is re-published when its rockspec
  changes on `master` (`scm.yml`).
- **The regression script is part of the repository** (`spec/regression.lua`, run with
  `lua spec/regression.lua`): an end-to-end tour of every feature that checks each result and
  exits with status 1 on a failure. CI runs it on every Lua version after busted.
- CI no longer checks out lua-table. New tests: `findall`/`split` return plain lists,
  `Nfa` structures carry no metatable, `acceptingStates` copies its argument, and lua-reg loads
  without luatable. 158 tests in all: 157 without `#knownbug`, 150 without `#perf` too.
- **Known issue P2-15** (README *Known issues*, a `#knownbug` test, first item of the Roadmap):
  a wide `{n,m}` range over a pattern that isn't one unit repeated a range of times is slow:
  different units (`(a|b*){1,300}` on a long run of b's), counts with a gap (`(a|aaa){1,300}`),
  or a unit written rotated (`(a(ba)*b){1,300}`, which is `(ab)+`).
- New tests check that the rewritten repeats keep their language (against the unchanged
  `Nfa:times`, with bodies whose counts have a gap that must not be rewritten), that a counted
  unit matches in linear time, test `Nfa:nonEmpty`, and check that a backreference inside its own
  group is still rejected through a rewritten repeat.
- **Performance tests** (`spec/perf_spec.lua`, tagged `#perf`): speed and memory against a
  baseline measured in the same run, with helpers `h.per_op`, `h.retained` and `h.allocated` in
  `spec/helpers.lua`.
- The Roadmap gains "virtual copies": automata whose size doesn't depend on `{n,m}` bounds.

## (0.5.1) 21/11/2026
The first release on LuaRocks (`luarocks install lua-reg`). The engine is unchanged since 0.5.0:
this release adds packaging, CI on more Lua versions and documentation.

### New
- **LuaRocks.** Rockspecs in `rockspecs/`: `lua-reg-0.5.1-1` (the `v0.5.1` tag) and
  `lua-reg-scm-1` (`master`). They install the modules `luareg`, `luareg.parser` and
  `luareg.nfa`, depend on `luatable ~> 0.8` (lua-table's first stable rock), and have a busted
  `test` section, so `luarocks test` runs the suite (skipping `#knownbug` tests). The README's
  Installation section now starts with `luarocks install lua-reg` and calls the dependency
  lua-table (the project) or `luatable` (the rock and module) throughout.

### Tests and docs
- **Known issue P2-14** (README *Known issues*, a `#knownbug` test, first item of the Roadmap): a
  wide `{n,m}` range over a pattern that can match `""` is slow, e.g. `(a*){0,300}` on 300 a's
  takes ~180 ms against 2 ms for `(a){0,300}`. Results are correct.
- **CI.** A GitHub Actions workflow (`.github/workflows/test.yml`) runs the busted suite on
  Lua 5.1, 5.2, 5.3, 5.4 and LuaJIT 2.1 on every push and pull request. All 139 tests pass on
  each of them with no code changes, so the README now lists them as supported instead of
  "tested on Lua 5.4 only", and the CI item is gone from the Roadmap.

## (0.5.0) 16/11/2026
Versions now follow [semantic versioning](https://semver.org): this release comes after 0.04.
The parser and the search engine were rewritten, and every issue found in an audit of the
engine is fixed (the IDs P0-1 … P3-10 below also name their regression tests in `spec/`).
Some changes break code written for 0.04: see *Upgrading from 0.04* in the README.

### Breaking changes
- **Group numbering.** Groups are numbered by their `(` from left to right, as in other engines,
  and a quantified group counts once: in `(ab(123))+(000)*`, `\1` is `(ab(123))`, `\2` is `(123)`
  and `\3` is `(000)`. They used to be numbered outermost first, and `(a)*` took two numbers
  (`\1` = `(a)*`, `\2` = `(a)`)
- **Strict syntax.** A malformed pattern raises an error that names the position, instead of being
  matched literally: unbalanced `(`, `)`, `[`, `]` (P2-2), a stray `}`, a quantifier with nothing
  to repeat (`*a`, `+`) or after another quantifier (`a**`, `a*?`), a bad count (`a{1,2,3}`,
  `a{1.5}`, `a{x}`; no more warning printed to stdout), an empty set `[]`, a trailing `:` (P3-2).
  Write a literal `]` as `:]`, e.g. `:[abc:]`
- **Escaped letters and digits are errors** (`:a`, `:5`), reserved for future classes such as
  `:d`; punctuation can still be escaped
- **Empty matches are reported.** `Reg"a*":find"bbb"` returns `"", 1` (it was `"", 0`), and
  `findall`/`finder`/`split` include empty matches, following Lua 5.4's `string.gmatch`:
  `Reg"a*":findall"baaac"` gives `"", "aaa", ""`
- **`{,n}` allows zero repetitions** (0 to n), as in other regex engines; it used to mean 1 to n
- **A lone `|` matches the empty string** (two empty alternatives); it used to match a literal `|`
- **A negative `init` in `find(str, init)` counts from the end** of the string, as in
  `string.find` (it used to be treated as 1); `init` may also be a numeric string, and anything
  else raises *bad argument #2 to 'find'*
- **The modules are namespaced.** `parser.lua` and `nfa.lua` moved to `src/luareg/`:
  `require "nfa"` is now `require "luareg.nfa"` (and `"parser"` is `"luareg.parser"`).
  `require "luareg"` is unchanged

### New
- runs on Lua 5.2 – 5.4 too (`unpack` is now `table.unpack`, `table.maxn` replaced by a local
  helper); tested on 5.4
- a recursive-descent parser reads the pattern left to right and builds a syntax tree, replacing
  the token rules that scanned the whole pattern
- a one-pass search: `find(str, init)` returns the leftmost-longest match at `init` or later, and
  `finder`, `findall` and `split` share one iteration rule (matches come in order)
- arguments are checked like Lua's string functions: a `nil` subject is `""` in every method, a
  number subject or pattern becomes a string (`Reg"1":matches(1)`, `Reg(123)`), and any other type
  raises *bad argument #1 to 'matches' (string expected, got table)* (P3-1)
- errors are plain messages without color codes, and syntax errors point at the line that
  compiled the regex instead of a line in `parser.lua` (P3-8)
- Nfa class:
  - `Nfa.emptyWord()`: an nfa that accepts only the empty string;
  - `Nfa.default` edges, taken on a character that has no edge of its own (they replace the
    `undeft` function);
  - `Nfa:search(str, init)` (start and end of the leftmost-longest match),
    `Nfa:startStates()` and `Nfa:step(states, char)`;
  - `Nfa.concatAll(list)` and `Nfa.unionAll(list)`, which build an nfa from many operands and
    copy each one once

### Fixed
- wrong results (P0):
  - a failed compile no longer breaks later ones: each parse keeps its own group and
    backreference lists (P0-1)
  - `?` after a group no longer accepts wrong strings, e.g. `(a*b)?` matching `a` (P0-2)
  - `{n,m}` after a group no longer accepts wrong strings, e.g. `(ba*|c){1,2}` matching `ca` (P0-3)
  - zero bounds work: `{0,m}` allows 0 to m repetitions and `{0,}` is `*` (P0-4)
  - `|` works outside a group (`a|b`, `x(a)|b`), and an escaped `:|` can be quantified (P0-5)
- crashes and hangs (P1):
  - a `%` inside a set no longer crashes: `[%]`, `[a%]`, `[%a-c]` (P1-1)
  - an unterminated quantifier such as `[a]{2` or `(a){2` raises an "unterminated quantifier"
    error instead of overflowing the stack (P1-2)
  - an empty group `()` matches only the empty string, also with a quantifier (`()*`, `(){2}`)
    and in a union: `(a|())` means "a or nothing" (P1-3)
  - `{,0}` and negative lower bounds such as `{-1,2}` are rejected with a quantifier error
    instead of crashing or being accepted (P1-4)
  - the empty pattern `Reg ""` (and `Reg(nil)`) matches only the empty string (P1-5)
  - a group inside a set, like the `(a)` of `[(a)](b)\1`, no longer takes a group number, so
    `\1` refers to `(b)` instead of failing to compile (P1-6)
  - a backreference inside the group it refers to, like `(a\1)`, raises an error instead of
    overflowing the stack (P1-7)
- parsing, search and speed (P2):
  - an escape inside a set is not part of the set: `[:]a]` is `]` or `a` (P2-1)
  - an empty alternative works: `(a|)` is "a or nothing", and so are `(|a)`, `(a||b)`, `a|`
    (P2-3)
  - a backreference can be quantified: `(a)\1*` (P2-4)
  - escapes pair up from the left: `:::*` is a literal `:` followed by a literal `*` (P2-5)
  - a `)` inside a set doesn't close a group: `(a[)]b)` matches `a)b` (P2-6)
  - `{n}` counts apply to single characters: `a{2}` matches `aa` (P2-7)
  - `finder` returns indices into the original string, and ends (P2-8)
  - `find` no longer skips earlier matches or misses one-character inputs, so `findall` returns
    matches in order and `split` finds every split point (P2-9)
  - set complement works: `[^abc]` accepts every other character, also inside groups, unions and
    repeats (P2-10)
  - long input (P2-11): `matches` loops over the characters instead of recursing (300,000
    characters take about 1 s; it used to run out of memory), and searching is linear (`a*b` on
    20,000 characters takes 0.1 s; `find` used to be O(n³))
  - big patterns compile in linear time (P2-12): `[a]{1000}` takes milliseconds instead of 6 s,
    and long literals or many alternatives no longer slow down quadratically
  - a wide `{n,m}` range matches in time linear in the subject (P2-13): `[a]{1,1000}` on 1,000
    characters takes about 7 ms instead of 1.7 s, and its nfa has half the states. `{n,m}` is
    built as m copies whose accepting states, from the n-th on, are accepting, instead of a
    chain of optional copies that kept every copy left active (that chain came from the P0-3
    fix; 0.04 was fast here only through the bug P0-3 fixed)
- robustness and code quality (P3):
  - `Nfa:addEdge` changes only the given state: edge lists are never changed in place, so lists
    that several states share (after `..`, `star`, `plus`) stay intact (P3-6)
  - `Nfa.new` copies the tables it is given (it used to keep them and set their metatable), and
    counts states and checks for emptiness without `#`, so an nfa without `edges[1]` is no longer
    taken for an empty one (P3-7)
  - compiling a regex no longer sets a global `nfa` (P3-9)
  - `copy`, `..`, `+`, `star` and `plus` keep an nfa's start state when it isn't state 1
    (`Nfa{ ..., start = 3 }`); they used to assume state 1 (P3-10)
  - removed unused local variables from the sources

### Tests and docs
- a busted unit test suite (`spec/`), with a regression test for every fix above
- README: two examples fixed (a literal `:` must be escaped as `::`; the backreference sample
  follows the documented group numbering), new *Limitations* and *Upgrading from 0.04* sections,
  and a roadmap of what is still missing

## (0.04) 17/07/2018:
- updated code due to luatable update
- added set-complement feature
- various fix in nfa class
- token rules for char now are unified into tk_chars

## (0.03) 28/06/2018:
- added: Reg.find(), Reg.finder(), Reg.split()
- improved Reg.split()
- now reserved characters can be escaped with ':' 

## (0.02) 17/06/2018:
- optimized epsilon_closure of nfa, now is about 2x faster
- fixed a bug into tk_groups (_token.input_ instead of _token.value_)
- fixed a bug about the wrong behavior of tk_group (solved by balancing brakets)
- added token-rules for group-backreference
- now token:isSimple() is a property
- added Reg:findall()
- fixed a bug into tk_char_star, tk_char_plus and tk_char_opt
- implemented unions inside groups: `(A|B|C)`
- some fix about unions of expressions

## (0.01) 03/06/2018:
- added: group, group star, group plus
- added token-rule to fix groups inside a set
- fixed a bug inside tk_sets
- code clean-up and optimization for tk_sets and tk_groups
- new quantifier: ?
- new token-rules: char_opt, set_opt, grp_opt
- added new quantifiers: {n}, {n, m}, {,n}, {n,} and corresponding tokens