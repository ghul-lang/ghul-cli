#!/usr/bin/env bash
# Usage: tests/compiler-has.sh <version> <capability>
#
# Exits 0 if the installed compiler at <version> lists <capability> when
# asked with --session-capabilities, as the REPL asks it, and 1 if it
# doesn't, doesn't answer, or isn't installed.
set -u

store="${XDG_CACHE_HOME:-$HOME/.cache}/ghul-cli/compilers"
version="$1"
want="$2"

for dir in "$store/llvm/$version" "$store/native/$version" "$store/dotnet/$version"; do
    if [ -x "$dir/ghul-compiler" ]; then
        names="$("$dir/ghul-compiler" --session-capabilities 2>/dev/null)" || exit 1
    elif [ -f "$dir/ghul.dll" ]; then
        names="$(dotnet "$dir/ghul.dll" --session-capabilities 2>/dev/null)" || exit 1
    else
        continue
    fi

    for name in $names; do
        [ "$name" = "$want" ] && exit 0
    done

    exit 1
done

exit 1
