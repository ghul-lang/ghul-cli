#!/usr/bin/env bash
# End-to-end test of the Jupyter kernel in the native session, which needs
# no .NET: `ghul jupyter --target native install` writes a kernelspec, and the
# test client starts the kernel from it the way a front end launched from a
# desktop does, then drives it through what a notebook does.
#
#   tests/jupyter-native.sh [ghul]
#
# With no argument it builds the CLI and runs it on .NET; given the path of
# a Native AOT ghul, it tests that binary, which is what a machine without
# .NET runs. Either way the client, a .NET program, is the front end.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"

cleanup() {
    for pid_file in "$scratch"/*/kernel.pid; do
        [[ -f "$pid_file" ]] || continue

        local_pid="$(cat "$pid_file")"

        if [[ -n "$local_pid" ]] && kill -0 "$local_pid" 2>/dev/null; then
            kill "$local_pid" 2>/dev/null || true
        fi
    done

    rm -rf "$scratch"
}

trap cleanup EXIT INT TERM

# Built before the scratch HOME is set, since building needs the real one's
# package cache and local tool manifest.
if [[ $# -gt 0 ]]; then
    ghul=("$(cd "$(dirname "$1")" && pwd)/$(basename "$1")")
else
    dotnet build -nologo -c Debug "$repo_root/cli/ghul-cli.ghulproj" -o "$scratch/cli" >&2
    ghul=(dotnet "$scratch/cli/ghul-cli.dll")
fi

dotnet build -nologo -c Debug "$repo_root/tests/jupyter-client/jupyter-client.ghulproj" -o "$scratch/client" >&2

export HOME="$scratch/home"
mkdir -p "$HOME"

echo "jupyter-native: installing the native compiler and ghul-llvm under the scratch HOME..." >&2

"${ghul[@]}" install compiler --compiler-host native >/dev/null
"${ghul[@]}" install llvm >/dev/null

export JUPYTER_DATA_DIR="$scratch/jupyter"

"${ghul[@]}" jupyter --target native install >/dev/null

spec="$JUPYTER_DATA_DIR/kernels/ghul/kernel.json"

for want in '"jupyter"' '"--target","native"' '"kernel"' '"{connection_file}"'; do
    if ! grep -qF -- "$want" "$spec"; then
        echo "jupyter-native: the kernelspec is missing $want" >&2
        cat "$spec" >&2
        exit 1
    fi
done

echo "jupyter-native: driving the kernel from its kernelspec..." >&2

# A compiler with the session capability counted-value writes a native
# cell's value with its length, so a value can span lines; the client checks
# those values only then.
compiler_version="$("${ghul[@]}" version | sed -n 's/^ghul\.compiler //p')"
if "$repo_root/tests/compiler-has.sh" "$compiler_version" counted-value; then
    export MULTILINE_VALUES=1
fi

dotnet "$scratch/client/jupyter-client.dll" "$spec" "$scratch/session" --native

"${ghul[@]}" jupyter uninstall >/dev/null

if [[ -d "$JUPYTER_DATA_DIR/kernels/ghul" ]]; then
    echo "jupyter-native: uninstall left the kernelspec behind" >&2
    exit 1
fi

echo "jupyter-native: all checks passed"
