#!/usr/bin/env bash
# Checks that a release tag matches the repo and writes the GitHub Release notes.
#
# Usage: bash .github/scripts/release-meta.sh <tag> [out-dir]
#
#   <tag>      release tag, e.g. v0.6.0
#   [out-dir]  where notes.md is written (default: current directory)
#
# Run it from the repository root. On success it prints VERSION=, ROCK_VERSION= and ROCKSPEC=
# lines (the release workflow appends them to $GITHUB_ENV); errors go to stderr with exit status 1.
set -euo pipefail

fail() {
   echo "release-meta: $*" >&2
   exit 1
}

[ $# -ge 1 ] || fail "usage: release-meta.sh <tag> [out-dir]"
TAG=$1
OUT_DIR=${2:-.}

[[ $TAG =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "tag '$TAG' is not of the form vX.Y.Z"
VERSION=${TAG#v}

# highest revision of the rockspec for this version (a -2 fix-up wins over -1)
ROCKSPEC=$(ls rockspecs/lua-reg-"$VERSION"-*.rockspec 2>/dev/null | sort -V | tail -n 1 || true)
[ -n "$ROCKSPEC" ] || fail "no rockspec rockspecs/lua-reg-$VERSION-<rev>.rockspec"
ROCK_VERSION=$(basename "$ROCKSPEC" .rockspec)
ROCK_VERSION=${ROCK_VERSION#lua-reg-}

grep -qF "version = \"$ROCK_VERSION\"" "$ROCKSPEC" \
   || fail "$ROCKSPEC does not declare version = \"$ROCK_VERSION\""
grep -qF "tag = \"$TAG\"" "$ROCKSPEC" \
   || fail "$ROCKSPEC does not point to tag = \"$TAG\""
grep -qF "__VERSION = \"$VERSION\"" src/luareg.lua \
   || fail "Reg.__VERSION in src/luareg.lua is not \"$VERSION\""
grep -qF "# Lua-Reg $VERSION" README.md \
   || fail "the README title is not '# Lua-Reg $VERSION'"
grep -qF "\"$VERSION\"" spec/regression.lua \
   || fail "spec/regression.lua does not check version \"$VERSION\""

# the changelog section starting with '## (X.Y.Z)', up to the next '## ' heading
NOTES=$(awk -v h="## ($VERSION)" 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on' changelog.md)
[ -n "$(printf '%s' "$NOTES" | tr -d '[:space:]')" ] \
   || fail "changelog.md has no '## ($VERSION)' section (or it is empty)"

mkdir -p "$OUT_DIR"
{
   printf '%s\n' "$NOTES" | sed -e '/./,$!d'   # drop leading blank lines
   printf '\n---\nInstall: `luarocks install lua-reg %s`\n' "$VERSION"
} > "$OUT_DIR/notes.md"

echo "VERSION=$VERSION"
echo "ROCK_VERSION=$ROCK_VERSION"
echo "ROCKSPEC=$ROCKSPEC"
