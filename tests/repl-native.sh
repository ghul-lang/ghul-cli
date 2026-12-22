#!/usr/bin/env bash
# Runs two cells through `ghul repl --target native` with the given ghul, under
# a scratch HOME. Given a Native AOT ghul, this is the terminal REPL a
# machine without .NET runs: its native session starts threads of its own,
# which the managed build that the smoke test uses never does under AOT.
#
#   tests/repl-native.sh <ghul>
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: tests/repl-native.sh <ghul>" >&2
    exit 2
fi

ghul="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
scratch="$(mktemp -d)"

trap 'rm -rf "$scratch"' EXIT

export HOME="$scratch/home"
mkdir -p "$HOME"

echo "repl-native: installing the native compiler and ghul-llvm under the scratch HOME..." >&2

"$ghul" install compiler --compiler-host native >/dev/null
"$ghul" install llvm >/dev/null

echo "repl-native: running two cells in the native session..." >&2

if ! out="$(printf 'let x = 41\nx + 1\n' | timeout 300 "$ghul" repl --target native 2>"$scratch/repl.err")"; then
    echo "repl-native: ghul repl failed:" >&2
    cat "$scratch/repl.err" >&2
    exit 1
fi

if [[ "$out" != *"int: 42"* ]]; then
    echo "repl-native: expected the second cell to print 'int: 42', got:" >&2
    echo "$out" >&2
    cat "$scratch/repl.err" >&2
    exit 1
fi

echo "repl-native: all checks passed"
