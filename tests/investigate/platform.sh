#!/usr/bin/env bash
# Investigation only: runs a Native AOT ghul on macOS with no .NET and no Node
# on the PATH, and reports every step rather than stopping at the first
# failure.
#
#   tests/investigate/platform.sh <path to the ghul binary>
set -uo pipefail

binary="${1:?usage: platform.sh <ghul binary>}"

# A home with no symlink in its path: under /var/folders, which is
# /private/var/folders, the loader's main-module check fails.
home="$HOME/ghul-inv-home-$$"
mkdir -p "$home/bin"
cp "$binary" "$home/bin/ghul"
chmod +x "$home/bin/ghul"

clean_path="$home/bin:/usr/bin:/bin:/usr/sbin:/sbin"
results=()

run() {
    env -i HOME="$home" PATH="$clean_path" TMPDIR="${TMPDIR:-/tmp}" "$@"
}

step() {
    local label="$1"; shift
    echo "::group::$label"
    echo "+ $* (in $PWD)"
    run "$@"
    local code=$?
    echo "exit $code"
    echo "::endgroup::"
    results+=("$code	$label")
    return $code
}

for hidden in dotnet node; do
    run sh -c "command -v $hidden" && echo "WARNING: $hidden is on the clean PATH"
done

step "version" ghul --version
step "install node" ghul install node
step "ghul version" ghul version

project_in() {
    local base="$1" tag="$2"
    mkdir -p "$base"
    cd "$base" || return
    step "$tag: new" ghul new hello
    cd hello || return
    step "$tag: project show" ghul project show
    step "$tag: project compiler" ghul project compiler
    step "$tag: build wasm" ghul build --target wasm
    echo "::group::$tag: out tree"; find . -not -path './.git/*' | head -60; echo "::endgroup::"
    if [ ! -f out/wasm/hello.mjs ]; then
        step "$tag: response file" ghul project response-file --target wasm --output "$base/diag.rsp"
        echo "::group::$tag: response file"; head -c 4000 "$base/diag.rsp"; echo; echo "::endgroup::"
        compiler="$(run ghul project compiler 2>/dev/null | head -n 1)"
        echo "compiler command: $compiler"
        step "$tag: compiler by hand" sh -c "$compiler @$base/diag.rsp; echo compiler-exit \$?"
        echo "::group::$tag: out tree after"; find . -not -path './.git/*' | head -60; echo "::endgroup::"
    fi
    step "$tag: run wasm" ghul run --target wasm
    step "$tag: test wasm (ghul-testing source library)" ghul test --target wasm
    cd / || return
}

echo "pwd -P of mktemp: $(cd "$(mktemp -d)" && pwd -P)"
project_in "$(mktemp -d)/p" "var-folders"
project_in "$HOME/ghul-inv-$$" "home"

echo "::group::dotnet target, with .NET on the PATH"
cd "$(mktemp -d)" && env HOME="$home" PATH="$home/bin:$PATH" ghul new dn --target dotnet && cd dn && \
    env HOME="$home" PATH="$home/bin:$PATH" ghul run --target dotnet; echo "dotnet run exit $?"
echo "::endgroup::"

echo "=== summary ==="
printf '%s\n' "${results[@]}"
