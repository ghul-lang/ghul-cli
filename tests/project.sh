#!/usr/bin/env bash
# End-to-end test of building and running a project described by a
# ghul-project.json, driving the built CLI as an installed tool would run,
# under a scratch HOME so the compiler is installed on demand.
#
# The wasm checks build with the runtime library, which carries the core
# sources, fetched from Git
# and run the program under Node.js.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
config="$repo_root/ghul-test.json"
trap 'rm -rf "$scratch" "$config"' EXIT

dotnet build -nologo -c Debug "$repo_root/cli/ghul-cli.ghulproj" -o "$scratch/build" >&2
cli="$scratch/build/ghul-cli.dll"

# The local tools, ghul-test among them, are found in the packages folder
# under the real HOME, which the scratch HOME would otherwise hide; the
# tool cache under the scratch HOME is rebuilt from it before they run.
export NUGET_PACKAGES="${NUGET_PACKAGES:-$HOME/.nuget/packages}"
export HOME="$scratch/home"
export XDG_CACHE_HOME="$scratch/cache"
mkdir -p "$HOME"

# What the last ghul command wrote to standard error, shown when a step fails.
fail() {
    echo "project: $1" >&2
    if [[ -s "$scratch/step.err" ]]; then
        echo "project: the last ghul command wrote to standard error:" >&2
        cat "$scratch/step.err" >&2
    fi
    exit 1
}

check() {
    local got="$1" want="$2" label="$3"
    [[ "$got" == "$want" ]] || fail "$label: expected '$want', got '$got'"
}

# A program in two files, so the build has to find both through the globs.
program="$scratch/greeter"
mkdir -p "$program/src"
cat > "$program/ghul-project.json" <<'JSON'
{
    // a comment and a trailing comma, both of which a manifest may carry
    "name": "greeter",
    "targets": ["wasm"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } },
}
JSON
cat > "$program/src/main.ghul" <<'GHUL'
namespace Greeter is
    use IO.Std.write_line

    entry(args: string[]) is
        write_line(greeting(if args.count > 0 then args[0] else "world" fi))
    si
si
GHUL
cat > "$program/src/greeting.ghul" <<'GHUL'
namespace Greeter is
    greeting(name: string) -> string => "hello, {name}"
si
GHUL

echo "project: a two-file program builds..." >&2
(cd "$program" && dotnet "$cli" build) >&2 || fail "ghul build failed"
[[ -f "$program/out/wasm/greeter.wasm" ]] || fail "expected out/wasm/greeter.wasm"
[[ -f "$program/out/wasm/greeter.mjs" ]] || fail "expected the greeter.mjs loader beside the build"

echo "project: a changed program builds again with what is on the machine, and no git or network..." >&2
mkdir -p "$scratch/no-git"
printf '#!/bin/sh\necho "git $*" >> "%s"\nexit 1\n' "$scratch/git-calls" > "$scratch/no-git/git"
chmod +x "$scratch/no-git/git"
offline() {
    PATH="$scratch/no-git:$PATH" HTTPS_PROXY=http://127.0.0.1:1 HTTP_PROXY=http://127.0.0.1:1 \
        dotnet "$cli" "$@"
}
sed -i.bak 's/hello, /still, /' "$program/src/greeting.ghul"
out="$(cd "$program" && offline run -- offline 2>"$scratch/step.err")" || fail "ghul run offline failed"
check "$out" "still, offline" "an offline build's output"
mv "$program/src/greeting.ghul.bak" "$program/src/greeting.ghul"
touch "$program/src/greeting.ghul"
[[ ! -e "$scratch/git-calls" ]] || fail "a second build started git: $(cat "$scratch/git-calls")"

echo "project: a run builds again only when the compiler on the machine changes, with no git or network..." >&2
(cd "$program" && offline run > /dev/null 2>"$scratch/step.err") || fail "ghul run failed"
touch "$scratch/before-unchanged-run"
sleep 0.1
out="$(cd "$program" && offline run 2>"$scratch/step.err")" || fail "an unchanged ghul run failed"
check "$out" "hello, world" "an unchanged run's output"
[[ "$program/out/wasm/greeter.wasm" -ot "$scratch/before-unchanged-run" ]] || fail "an unchanged run built the project again"
held_compiler="$(ls -d "$XDG_CACHE_HOME"/ghul-cli/compilers/*/*/ | head -1)"
newer_compiler="$(dirname "$held_compiler")/9999.0.0"
cp -r "$held_compiler" "$newer_compiler"
out="$(cd "$program" && offline run 2>"$scratch/step.err")" || fail "ghul run with a newer compiler failed"
check "$out" "hello, world" "the output of a run with a newer compiler"
[[ "$program/out/wasm/greeter.wasm" -nt "$scratch/before-unchanged-run" ]] || fail "a run with a newer compiler reused the old build"
rm -rf "$newer_compiler"
[[ ! -e "$scratch/git-calls" ]] || fail "a repeated run started git: $(cat "$scratch/git-calls")"

echo "project: a range that nothing on the machine is in is named when nothing can be fetched..." >&2
mkdir -p "$scratch/unheld"
cat > "$scratch/unheld/ghul-project.json" <<'JSON'
{ "name": "unheld", "targets": ["wasm"], "sources": ["*.ghul"], "dependencies": { "ghul-runtime": { "version": "^9999.0.0" } } }
JSON
echo 'IO.Std.write_line("never")' > "$scratch/unheld/main.ghul"
if err="$(cd "$scratch/unheld" && offline build 2>&1)"; then
    fail "expected a build with no ghul-runtime in its range to fail"
fi
[[ "$err" == *"ghul-runtime ^9999.0.0: cannot list releases"*"; on this machine: "[0-9]* ]] || fail "unexpected message for a range nothing is in: $err"

echo "project: 'ghul run <script>' still runs the script, beside a manifest..." >&2
cat > "$program/script.ghul" <<'GHUL'
entry() is
    IO.Std.write_line("the script, not the project")
si
GHUL
out="$(cd "$program" && dotnet "$cli" run script.ghul 2>"$scratch/step.err")"
check "$out" "the script, not the project" "ghul run <script> output"

echo "project: a library builds..." >&2
library="$scratch/shapes"
mkdir -p "$library/src"
cat > "$library/ghul-project.json" <<'JSON'
{ "name": "shapes", "kind": "library", "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } } }
JSON
cat > "$library/src/shapes.ghul" <<'GHUL'
namespace Shapes is
    area(width: int, height: int) -> int => width * height
si
GHUL
# A wasm library is compiled into a program from source; built on its own
# it is only checked, and writes nothing.
(cd "$library" && dotnet "$cli" build) >&2 || fail "ghul build of a library failed"

echo "project: a library is not run..." >&2
if err="$(cd "$library" && dotnet "$cli" run 2>&1 >/dev/null)"; then
    fail "expected ghul run of a library to fail"
fi
[[ "$err" == *"ghul: shapes: library cannot be run"* ]] || fail "unexpected message for running a library: $err"

echo "project: a project ghul can't build names what does, and an editor still reads it..." >&2
sed -i.bak 's/"kind": "library",/"kind": "library", "built-by": ".\/build.sh",/' "$library/ghul-project.json"
for verb in build run test; do
    if err="$(cd "$library" && dotnet "$cli" "$verb" 2>&1 >/dev/null)"; then
        fail "expected ghul $verb of a project with built-by to fail"
    fi
    [[ "$err" == *"ghul: shapes: ghul can't build this project: run ./build.sh"* ]] || fail "unexpected message for ghul $verb with built-by: $err"
done
(cd "$library" && dotnet "$cli" project response-file --output "$scratch/built-by.rsp" --source-globs "$scratch/built-by.globs") >&2 \
    || fail "ghul project response-file failed with built-by"
check "$(cat "$scratch/built-by.globs")" "src/**/*.ghul" "source globs with built-by"

echo "project: a project under a collection takes its defaults..." >&2
collection="$scratch/collection"
mkdir -p "$collection/hello-there"
cat > "$collection/ghul-project.json" <<'JSON'
{
    "kind": "collection",
    "defaults": {
        "targets": ["wasm"],
        "sources": ["*.ghul"],
        "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } }
    }
}
JSON
echo '{}' > "$collection/hello-there/ghul-project.json"
cat > "$collection/hello-there/hello.ghul" <<'GHUL'
IO.Std.write_line("hello from a collection")
GHUL
out="$(cd "$collection/hello-there" && dotnet "$cli" run 2>"$scratch/step.err")"
check "$out" "hello from a collection" "a project under a collection"
shown="$(cd "$collection/hello-there" && dotnet "$cli" project show 2>"$scratch/step.err")"
[[ "$shown" == *'"name": "hello-there"'* && "$shown" == *'"version": ">=0.0.0"'* ]] ||
    fail "unexpected ghul project show output: $shown"

echo "project: a manifest with a problem fails with the problem..." >&2
broken="$scratch/broken"
mkdir -p "$broken/src"
cat > "$broken/ghul-project.json" <<'JSON'
{ "name": "Broken Name" }
JSON
if err="$(cd "$broken" && dotnet "$cli" build 2>&1)"; then
    fail "expected a manifest with a bad name to fail"
fi
[[ "$err" == *"ghul: ghul-project.json: name:"* ]] || fail "unexpected message for a bad manifest: $err"

echo "project: a dotnet program builds with the runtime beside it, and runs..." >&2
dotnet_program="$scratch/dotnet-program"
mkdir -p "$dotnet_program/src"
cat > "$dotnet_program/ghul-project.json" <<'JSON'
{ "name": "dotnet-program", "targets": ["dotnet"], "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } }, "dotnet": { "invariant-globalization": true } }
JSON
printf 'use default\nwrite_line("{[1, 2, 3] |> map(x => x * 2) |> sum()}")\n' > "$dotnet_program/src/main.ghul"
out="$(cd "$dotnet_program" && dotnet "$cli" run 2>"$scratch/step.err")" || fail "ghul run of a dotnet program failed"
[[ "$out" == "12" ]] || fail "unexpected output from a dotnet program: $out"
[[ -f "$dotnet_program/out/dotnet/dotnet-program.exe" ]] || fail "a dotnet build wrote no out/dotnet/dotnet-program.exe"
[[ -f "$dotnet_program/out/dotnet/ghul-runtime.dll" ]] || fail "a dotnet build put no ghul-runtime.dll beside the program"
grep -q '"System.Globalization.Invariant":true' "$dotnet_program/out/dotnet/dotnet-program.runtimeconfig.json" \
    || fail "invariant globalization is not set: $(cat "$dotnet_program/out/dotnet/dotnet-program.runtimeconfig.json")"

echo "project: a {} project under a collection whose defaults list dotnet builds for dotnet..." >&2
dotnet_collection="$scratch/dotnet-collection"
mkdir -p "$dotnet_collection/member/src"
cat > "$dotnet_collection/ghul-project.json" <<'JSON'
{ "kind": "collection", "defaults": { "targets": ["dotnet"], "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } }, "dotnet": { "invariant-globalization": true } } }
JSON
echo '{}' > "$dotnet_collection/member/ghul-project.json"
printf 'IO.Std.write_line("from a collection member")\n' > "$dotnet_collection/member/src/main.ghul"
out="$(cd "$dotnet_collection/member" && dotnet "$cli" run 2>"$scratch/step.err")" || fail "ghul run of a collection member for dotnet failed"
[[ "$out" == "from a collection member" ]] || fail "unexpected output from a collection member built for dotnet: $out"
grep -q '"System.Globalization.Invariant":true' "$dotnet_collection/member/out/dotnet/member.runtimeconfig.json" \
    || fail "a collection's dotnet section did not reach its member's build"

echo "project: an editor's response file for dotnet references the runtime the build pairs..." >&2
(cd "$dotnet_program" && dotnet "$cli" project response-file --output "$scratch/dotnet.rsp") >&2 \
    || fail "ghul project response-file failed for a dotnet project"
grep -qx -- "--exclude-runtime-symbols" "$scratch/dotnet.rsp" || fail "the dotnet response file does not set aside the compiler's runtime: $(cat "$scratch/dotnet.rsp")"
grep -q -- "--reference .*ghul-runtime.dll" "$scratch/dotnet.rsp" || fail "the dotnet response file references no runtime: $(cat "$scratch/dotnet.rsp")"

echo "project: a dotnet build asking for a NuGet package is refused, saying where one can be had..." >&2
nuget_manifest="$scratch/nuget-manifest"
mkdir -p "$nuget_manifest/src"
cat > "$nuget_manifest/ghul-project.json" <<'JSON'
{ "name": "nuget-manifest", "targets": ["dotnet"], "dotnet": { "packages": { "Microsoft.Data.Sqlite": "9.0.0" } } }
JSON
if err="$(cd "$nuget_manifest" && dotnet "$cli" build 2>&1)"; then
    fail "expected a manifest asking for a NuGet package to fail"
fi
[[ "$err" == *"not supported by ghul build; use a .ghulproj"* ]] || fail "unexpected message for a NuGet package: $err"

echo "project: ghul new --target dotnet writes a project for dotnet..." >&2
(cd "$scratch" && dotnet "$cli" new for-dotnet --target dotnet) >&2 || fail "ghul new --target dotnet failed"
grep -q '"dotnet"' "$scratch/for-dotnet/ghul-project.json" || fail "ghul new --target dotnet wrote no dotnet target: $(cat "$scratch/for-dotnet/ghul-project.json")"

echo "project: a target the manifest does not list is refused..." >&2
if err="$(cd "$program" && dotnet "$cli" build --target native 2>&1)"; then
    fail "expected an unlisted target to fail"
fi
[[ "$err" == *"ghul: target native not in manifest; listed: wasm"* ]] || fail "unexpected message for an unlisted target: $err"

echo "project: --emit is refused for a wasm build..." >&2
if err="$(cd "$program" && dotnet "$cli" build --emit asm 2>&1)"; then
    fail "expected ghul build --emit asm on a wasm project to be refused"
fi
[[ "$err" == *"--emit: native target only"* ]] || fail "unexpected message for --emit on wasm: $err"

echo "project: 'ghul build' with no manifest fails..." >&2
empty="$scratch/empty"
mkdir -p "$empty"
if err="$(cd "$empty" && dotnet "$cli" build 2>&1)"; then
    fail "expected ghul build with no manifest to fail"
fi
[[ "$err" == *"ghul: no ghul-project.json in $empty"* ]] || fail "unexpected message for no manifest: $err"

echo "project: the editor files round-trip through the compiler ghul names..." >&2
response_file="$scratch/editor.rsp"
globs_file="$scratch/editor.globs"
(cd "$program" && dotnet "$cli" project response-file --output "$response_file" --source-globs "$globs_file") >&2 \
    || fail "ghul project response-file failed"
check "$(cat "$globs_file")" "src/**/*.ghul" "source globs file"
grep -q -- '^-o' "$response_file" && fail "the response file should not hold the output"
grep -q 'main.ghul' "$response_file" && fail "the response file should not hold the project's sources"
compiler="$(cd "$program" && dotnet "$cli" project compiler 2>"$scratch/step.err")"
[[ -n "$compiler" ]] || fail "ghul project compiler printed nothing"
editor_build="$scratch/editor-build"
mkdir -p "$editor_build"
(cd "$program" && eval "$compiler" "@$response_file" src/main.ghul src/greeting.ghul -o "$editor_build/greeter.wasm") >&2 \
    || fail "the compiler ghul named did not compile the project's sources with the response file"
[[ -f "$editor_build/greeter.wasm" ]] || fail "expected the editor round trip to produce greeter.wasm"

# The native compiler is published for Linux on x64 and arm64.
if [[ "$(uname -s)" == Linux && "$(uname -m)" =~ ^(x86_64|aarch64)$ ]]; then
    echo "project: an editor gets the native compiler the configuration's compiler-host names, as a build does..." >&2
    config_home="$scratch/config-home"
    mkdir -p "$config_home/ghul"
    echo '{ "defaults": { "compiler-host": "native" } }' > "$config_home/ghul/config.json"
    named="$(cd "$program" && XDG_CONFIG_HOME="$config_home" dotnet "$cli" project compiler --json 2>"$scratch/step.err")" || fail "ghul project compiler failed for compiler-host native"
    [[ "$named" == *"/compilers/llvm/"*"ghul-compiler"* ]] || fail "expected ghul project compiler to name the native compiler, got: $named"
    llvm_compiler="$(cd "$program" && XDG_CONFIG_HOME="$config_home" dotnet "$cli" project compiler 2>"$scratch/step.err")"
    (cd "$program" && XDG_CONFIG_HOME="$config_home" dotnet "$cli" project response-file --output "$scratch/llvm-built.rsp" --source-globs "$scratch/llvm-built.globs") >&2 \
        || fail "ghul project response-file failed for compiler-host native"
    (cd "$program" && eval "$llvm_compiler" "@$scratch/llvm-built.rsp" src/main.ghul src/greeting.ghul -o "$editor_build/llvm-built.wasm") >&2 \
        || fail "the native compiler ghul named did not compile the project's sources with the response file"
    [[ -f "$editor_build/llvm-built.wasm" ]] || fail "expected the llvm-built editor round trip to produce llvm-built.wasm"

    echo "project: --compiler-host chooses an editor's compiler, over the configuration..." >&2
    named="$(cd "$program" && dotnet "$cli" project compiler --json --compiler-host native 2>"$scratch/step.err")" || fail "ghul project compiler --compiler-host native failed"
    [[ "$named" == *"/compilers/llvm/"* ]] || fail "expected --compiler-host native to name the native compiler, got: $named"
    named="$(cd "$program" && XDG_CONFIG_HOME="$config_home" dotnet "$cli" project compiler --json --compiler-host auto 2>"$scratch/step.err")" || fail "ghul project compiler --compiler-host auto failed"
    [[ "$named" == *"/compilers/llvm/"* ]] || fail "expected --compiler-host auto to leave the choice to the configuration's compiler-host, got: $named"
    named="$(cd "$program" && XDG_CONFIG_HOME="$config_home" dotnet "$cli" project compiler --json --compiler-host wasm 2>"$scratch/step.err")" || fail "ghul project compiler --compiler-host wasm failed"
    [[ "$named" == *"/compilers/wasm/"* ]] || fail "expected --compiler-host wasm to win over the configuration's compiler-host, got: $named"
    (cd "$program" && dotnet "$cli" project response-file --compiler-host native --output "$scratch/host.rsp") >&2 \
        || fail "ghul project response-file --compiler-host native failed"
    if err="$(cd "$program" && dotnet "$cli" project compiler --compiler-host jvm 2>&1)"; then
        fail "expected --compiler-host jvm to be refused"
    fi
    [[ "$err" == *"--compiler-host: unknown host: jvm"* ]] || fail "unexpected message for --compiler-host jvm: $err"
fi

echo "project: GHUL_COMPILER_HOST is ignored with a warning..." >&2
err="$(cd "$program" && GHUL_COMPILER_HOST=wasm dotnet "$cli" project compiler 2>&1)" || fail "expected GHUL_COMPILER_HOST to be ignored, not refused: $err"
[[ "$err" == *"warning: GHUL_COMPILER_HOST ignored; use --compiler-host or defaults.compiler-host"* ]] || fail "unexpected message for GHUL_COMPILER_HOST: $err"
[[ "$(grep -c "GHUL_COMPILER_HOST" <<< "$err")" == 1 ]] || fail "expected the GHUL_COMPILER_HOST warning once: $err"

echo "project: a retired configuration key and a version 1 manifest key are refused..." >&2
retired_home="$scratch/retired-config-home"
mkdir -p "$retired_home/ghul"
echo '{ "defaults": { "prefer": ["wasm"] } }' > "$retired_home/ghul/config.json"
if err="$(cd "$program" && XDG_CONFIG_HOME="$retired_home" dotnet "$cli" project compiler 2>&1)"; then
    fail "expected defaults.prefer to be refused"
fi
[[ "$err" == *"defaults.prefer"* ]] || fail "unexpected message for defaults.prefer: $err"
old_key="$scratch/old-key-greeter"
cp -r "$program" "$old_key"
sed -i 's/"name": "greeter",/"name": "greeter",\n    "compiler-build": "llvm",/' "$old_key/ghul-project.json"
grep -q '"compiler-build": "llvm"' "$old_key/ghul-project.json" || fail "the test could not write compiler-build into the manifest"
if err="$(cd "$old_key" && dotnet "$cli" project compiler 2>&1)"; then
    fail "expected compiler-build to be refused"
fi
[[ "$err" == *"compiler-build"*"--compiler-host"* ]] || fail "unexpected message for compiler-build: $err"

echo "project: the editor files report a manifest's problems..." >&2
if err="$(cd "$broken" && dotnet "$cli" project response-file --output "$scratch/x.rsp" 2>&1)"; then
    fail "expected ghul project response-file to fail on a bad manifest"
fi
[[ "$err" == *"ghul: ghul-project.json: name:"* ]] || fail "unexpected message from ghul project response-file: $err"
if err="$(cd "$broken" && dotnet "$cli" project compiler 2>&1)"; then
    fail "expected ghul project compiler to fail on a bad manifest"
fi
[[ "$err" == *"ghul: ghul-project.json: name:"* ]] || fail "unexpected message from ghul project compiler: $err"

# A wasm program the overriding options below build.
wasm="$scratch/wasm-greeter"
mkdir -p "$wasm/src"
cat > "$wasm/ghul-project.json" <<'JSON'
{ "name": "wasm-greeter", "targets": ["wasm"], "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } } }
JSON
cat > "$wasm/src/main.ghul" <<'GHUL'
use default

entry() is
    write_line("hello with use default")
si
GHUL

echo "project: --library builds a wasm program against a library checkout..." >&2
git clone -q --depth 1 https://github.com/ghul-lang/ghul-runtime "$scratch/runtime-checkout"
# The run's stderr is kept and printed only where the run fails: a wasm run
# fetches the host and compiles before it writes anything, so a failure with
# the stderr discarded says nothing about which of those it was.
out="$(cd "$wasm" && dotnet "$cli" run --library "ghul-runtime=$scratch/runtime-checkout" \
    2>"$scratch/library-run.err")" \
    || { cat "$scratch/library-run.err" >&2; fail "ghul run with --library failed"; }
check "$out" "hello with use default" "wasm run output with --library"

if err="$(cd "$wasm" && dotnet "$cli" build --library "ghul-runtime=$scratch/no-such-core" 2>&1)"; then
    fail "expected --library naming a missing directory to fail"
fi
[[ "$err" == *"no-such-core"* ]] || fail "unexpected message for a missing library directory: $err"

echo "project: the runtime library's own manifest builds as its own library..." >&2
runtime_rsp="$scratch/runtime.rsp"
for target in wasm native; do
    (cd "$scratch/runtime-checkout" && dotnet "$cli" project response-file --target "$target" --output "$runtime_rsp") >&2 \
        || fail "ghul project response-file failed on the runtime library's own manifest for $target"
    grep -qx -- "--library-source ghul-runtime@[^=]*=$scratch/runtime-checkout" "$runtime_rsp" \
        || fail "expected the $target response file to declare the runtime checkout as the ghul-runtime library: $(cat "$runtime_rsp")"
    grep -q '\.ghul$' "$runtime_rsp" && fail "the $target response file should not list the runtime's sources, which are the project's own"
done
# An editor's round trip on native: the response file and the project's own
# sources, type-checked by the compiler ghul names.
compiler="$(cd "$scratch/runtime-checkout" && dotnet "$cli" project compiler)"
(cd "$scratch/runtime-checkout" && eval "$compiler" "@$runtime_rsp" --type-check $(find ghul-core/src ghul-runtime/src -name '*.ghul')) >&2 \
    || fail "the compiler did not check the runtime library's sources with its native response file"
(cd "$scratch/runtime-checkout" && dotnet "$cli" build --target wasm) >&2 \
    || fail "ghul build --target wasm failed on the runtime library's own manifest"

echo "project: --compiler builds with the command given..." >&2
compiler="$(cd "$wasm" && dotnet "$cli" project compiler)"
out="$(cd "$wasm" && dotnet "$cli" run --compiler "$compiler" 2>"$scratch/step.err")" || fail "ghul run with --compiler failed"
check "$out" "hello with use default" "wasm run output with --compiler"

if (cd "$wasm" && dotnet "$cli" build --compiler /bin/false >/dev/null 2>&1); then
    fail "expected a build with --compiler /bin/false to fail"
fi

echo "project: GHUL_COMPILER chooses the compiler, below --compiler, and GHUL_COMPILER_VERSION is refused..." >&2
if (cd "$wasm" && GHUL_COMPILER=/bin/false dotnet "$cli" build >/dev/null 2>&1); then
    fail "expected a build with GHUL_COMPILER=/bin/false to fail"
fi
out="$(cd "$wasm" && GHUL_COMPILER=/bin/false dotnet "$cli" run --compiler "$compiler" 2>"$scratch/step.err")" || fail "--compiler did not override GHUL_COMPILER"
check "$out" "hello with use default" "wasm run output with --compiler over GHUL_COMPILER"
if err="$(cd "$wasm" && GHUL_COMPILER=/bin/false GHUL_COMPILER_VERSION=latest dotnet "$cli" build 2>&1)"; then
    fail "expected a build with GHUL_COMPILER_VERSION set to fail"
fi
[[ "$err" == *"GHUL_COMPILER_VERSION not supported"* ]] || fail "unexpected message for GHUL_COMPILER_VERSION: $err"

echo "project: ghul new creates a project that builds and runs on wasm..." >&2
(cd "$scratch" && dotnet "$cli" new scaffolded 2>"$scratch/step.err") || fail "ghul new failed"
# ghul-llvm is released for Linux on x64 and arm64, where a new project lists
# native first so a bare build is native; elsewhere it lists wasm first.
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64|Linux-aarch64) new_targets='"targets": \["native", "wasm"\]' ;;
    *) new_targets='"targets": \["wasm", "native"\]' ;;
esac
grep -q "$new_targets" "$scratch/scaffolded/ghul-project.json" || fail "ghul new did not list the targets in this machine's order: $(cat "$scratch/scaffolded/ghul-project.json")"
[[ -f "$scratch/scaffolded/.gitignore" ]] || fail "ghul new wrote no .gitignore"
grep -q '"compiler": ">=' "$scratch/scaffolded/ghul-project.json" || fail "ghul new wrote no compiler floor"
! grep -q '"ghul-core"' "$scratch/scaffolded/ghul-project.json" || fail "ghul new wrote a ghul-core declaration"
grep -q '"ghul-runtime": { "version": ">=' "$scratch/scaffolded/ghul-project.json" || fail "ghul new wrote no ghul-runtime floor"
grep -q '"ghul-llvm": ">=' "$scratch/scaffolded/ghul-project.json" || fail "ghul new wrote no ghul-llvm floor for a project with a native target"
out="$(cd "$scratch/scaffolded" && dotnet "$cli" run --target wasm 2>"$scratch/step.err")" || fail "ghul run of a new project failed on wasm"
check "$out" "hello" "new project output on wasm"

echo "project: ghul test runs a new project's first test on wasm, with no warning..." >&2
grep -q '"ghul-testing": { "git": "https://github.com/ghul-lang/ghul-testing", "version": ">=' "$scratch/scaffolded/ghul-project.json" || fail "ghul new wrote no test section naming ghul-testing: $(cat "$scratch/scaffolded/ghul-project.json")"
out="$(cd "$scratch/scaffolded" && dotnet "$cli" test --target wasm 2>"$scratch/test-errors")" || fail "ghul test of a new project failed on wasm: $out $(cat "$scratch/test-errors")"
[[ "$out" == *"ok 1 - Tests.ExampleTests.adds"* ]] || fail "ghul test did not run the first test: $out"
! grep -q "warn:" "$scratch/test-errors" || fail "ghul test of a new project printed a warning: $(cat "$scratch/test-errors")"
cat >> "$scratch/scaffolded/tests/example_tests.ghul" <<'GHUL'

namespace Tests.More is
    @test()
    fails() is
        assert 1 + 1 == 3
    si
si
GHUL
if out="$(cd "$scratch/scaffolded" && dotnet "$cli" test --target wasm 2>"$scratch/step.err")"; then
    fail "expected ghul test to fail when a test fails: $out"
fi
[[ "$out" == *"not ok 2 - Tests.More.fails"* ]] || fail "ghul test did not report the failing test: $out"
out="$(cd "$scratch/scaffolded" && dotnet "$cli" test --target wasm -- --filter 'Tests.ExampleTests.*' 2>"$scratch/step.err")" || fail "ghul test did not pass the runner's arguments on: $out"

echo "project: ghul test captures and checks a program's snapshot cases on wasm..." >&2
mkdir -p "$scratch/snapshotted/src"
cat > "$scratch/snapshotted/ghul-project.json" <<'JSON'
{
    "name": "snapshotted",
    "kind": "program",
    "targets": ["wasm"],
    "sources": ["src/**/*.ghul"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } },
    "test": { "snapshots": "tests/snapshots" }
}
JSON
cat > "$scratch/snapshotted/src/main.ghul" <<'GHUL'
use default

let name = IO.Std.read_line() ?? "nobody"
write_line("hello {name}")
GHUL
if out="$(cd "$scratch/snapshotted" && dotnet "$cli" test 2>&1)"; then
    fail "expected ghul test to fail with no snapshot cases: $out"
fi
[[ "$out" == *"tests/snapshots: not found"* ]] || fail "unexpected message for a missing snapshots directory: $out"
out="$(cd "$scratch/snapshotted" && dotnet "$cli" test --capture 2>"$scratch/step.err")" || fail "ghul test --capture failed: $out"
[[ "$out" == *"ok 1 - default # captured"* ]] || fail "ghul test --capture did not capture the default case: $out"
check "$(cat "$scratch/snapshotted/tests/snapshots/default/run.expected")" "hello nobody" "captured snapshot"
mkdir -p "$scratch/snapshotted/tests/snapshots/alice"
echo alice > "$scratch/snapshotted/tests/snapshots/alice/run.in"
echo "hello alice" > "$scratch/snapshotted/tests/snapshots/alice/run.expected"
out="$(cd "$scratch/snapshotted" && dotnet "$cli" test 2>"$scratch/step.err")" || fail "ghul test of matching snapshots failed: $out"
[[ "$out" == *"ok 1 - alice"* && "$out" == *"ok 2 - default"* ]] || fail "ghul test did not run both snapshot cases: $out"
echo "hello bob" > "$scratch/snapshotted/tests/snapshots/alice/run.expected"
if out="$(cd "$scratch/snapshotted" && dotnet "$cli" test 2>"$scratch/step.err")"; then
    fail "expected ghul test to fail on a mismatched snapshot: $out"
fi
[[ "$out" == *"not ok 1 - alice"* && "$out" == *'line 1: expected "hello bob", got "hello alice"'* ]] || fail "ghul test did not report the mismatch: $out"

echo "project: ghul new refuses a directory that is not empty..." >&2
if err="$(cd "$scratch" && dotnet "$cli" new scaffolded 2>&1)"; then
    fail "expected ghul new to refuse a non-empty directory"
fi
[[ "$err" == *"ghul: scaffolded: directory not empty"* ]] || fail "unexpected message from ghul new: $err"

echo "project: a manifest naming a compiler version is refused..." >&2
old_wasm="$scratch/old-wasm"
mkdir -p "$old_wasm/src"
cat > "$old_wasm/ghul-project.json" <<'JSON'
{ "name": "old-wasm", "targets": ["wasm"], "compiler": "64.11.0" }
JSON
cat > "$old_wasm/src/main.ghul" <<'GHUL'
IO.Std.write_line("hello")
GHUL
if err="$(cd "$old_wasm" && dotnet "$cli" build --target wasm 2>&1)"; then
    fail "expected a manifest naming a compiler version to fail"
fi
[[ "$err" == *"compiler: obsolete; use requires.compiler"* ]] || fail "unexpected message for a compiler version: $err"

echo "project: a library that requires a newer compiler stops the build..." >&2
newer="$scratch/newer"
mkdir -p "$newer/app/src" "$newer/lib/src"
cat > "$newer/lib/ghul-project.json" <<'JSON'
{
    "name": "lib", "kind": "library", "targets": ["wasm"], "sources": ["src/*.ghul"],
    "requires": { "compiler": ">=999.0.0" },
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } }
}
JSON
cat > "$newer/lib/src/lib.ghul" <<'GHUL'
namespace Lib is
    greet() -> string => "hello from lib"
si
GHUL
cat > "$newer/app/ghul-project.json" <<'JSON'
{
    "name": "app", "targets": ["wasm"], "sources": ["src/*.ghul"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" }, "lib": { "path": "../lib" } }
}
JSON
echo 'IO.Std.write_line(Lib.greet())' > "$newer/app/src/main.ghul"
if err="$(cd "$newer/app" && dotnet "$cli" build 2>&1)"; then
    fail "expected a library that requires a newer compiler to stop the build: $err"
fi
[[ "$err" == *"lib: compiler "*" does not satisfy requires >=999.0.0; run ghul update"* ]] || fail "unexpected message for a library that requires a newer compiler: $err"

echo "project: a manifest with a host key is refused in favour of wasm.engine..." >&2
old_host="$scratch/old-host"
mkdir -p "$old_host/src"
cat > "$old_host/ghul-project.json" <<'JSON'
{ "name": "old-host", "targets": ["wasm"], "host": { "wasm": "node" } }
JSON
cp "$old_wasm/src/main.ghul" "$old_host/src/main.ghul"
if err="$(cd "$old_host" && dotnet "$cli" build --target wasm 2>&1)"; then
    fail "expected a manifest with a host key to fail"
fi
[[ "$err" == *"obsolete; use wasm.engine"* ]] || fail "unexpected message for a host key: $err"

echo "project: a manifest that declares no library is told the line to add..." >&2
undeclared="$scratch/undeclared"
mkdir -p "$undeclared/src"
cat > "$undeclared/ghul-project.json" <<'JSON'
{ "name": "undeclared", "targets": ["wasm"] }
JSON
cp "$old_wasm/src/main.ghul" "$undeclared/src/main.ghul"
if err="$(cd "$undeclared" && dotnet "$cli" build --target wasm 2>&1)"; then
    fail "expected a manifest with no libraries declared to fail"
fi
[[ "$err" == *'"ghul-runtime": { "version": ">='* && "$err" != *ghul-core* ]] || fail "unexpected message for undeclared libraries: $err"

echo "project: a native build fetches the ghul-llvm release chosen for its compiler..." >&2
(cd "$scratch" && dotnet "$cli" new native --target native 2>"$scratch/step.err") || fail "ghul new --target native failed"
grep -q '"targets": \["native"\]' "$scratch/native/ghul-project.json" || fail "ghul new --target native wrote no native target"
grep -q '"ghul-llvm": ">=' "$scratch/native/ghul-project.json" || fail "ghul new --target native wrote no ghul-llvm floor"
# a script run earlier may have fetched ghul-llvm already; this build must find none
rm -rf "${XDG_CACHE_HOME:?}/ghul-cli/tools/ghul-llvm"
if err="$(cd "$scratch/native" && GHUL_LLVM_RELEASES="file://$scratch/no-releases" dotnet "$cli" build 2>&1)"; then
    fail "expected a native build with no ghul-llvm release to fail"
fi
[[ "$err" == *"cannot list ghul-llvm releases: file://$scratch/no-releases: not found"* ]] || fail "unexpected message for a missing ghul-llvm release: $err"

# A program built for native links the native code its manifest names, and the
# native code a library it depends on names. The object is a few lines of C
# that call nothing, so the runner's own cc can build one the musl link takes.
if [[ "$(uname -s)" == Linux ]] && command -v cc >/dev/null; then
    echo "project: a native program links the native object its manifest names..." >&2
    adder="$scratch/adder"
    mkdir -p "$adder/src" "$adder/native"
    cat > "$adder/native/add.c" <<'C'
int ghul_test_add(int a, int b) { return a + b; }
C
    cc -c -O2 -fno-stack-protector "$adder/native/add.c" -o "$adder/native/add.o" >&2 || fail "cc could not build the native object"
    cat > "$adder/ghul-project.json" <<'JSON'
{
    "name": "adder",
    "targets": ["native"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } },
    "native": { "link": ["native/add.o"] }
}
JSON
    cat > "$adder/src/main.ghul" <<'GHUL'
@extern("", "ghul_test_add")
add(a: int, b: int) -> int

IO.Std.write_line("1 + 2 is {add(1, 2)}")
GHUL
    out="$(cd "$adder" && dotnet "$cli" run 2>"$scratch/step.err")" || fail "the native program naming a native object failed to build or run"
    check "$out" "1 + 2 is 3" "native program with a native object"

    echo "project: an object links into a C program, with the header beside it..." >&2
    query="$scratch/query"
    mkdir -p "$query/src"
    cat > "$query/ghul-project.json" <<'JSON'
{
    "name": "query",
    "kind": "object",
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } },
    "post-build": [["cc", "-Iout/native", "main.c", "out/native/query.o", "-lm", "-o", "out/main"]]
}
JSON
    cat > "$query/src/query.ghul" <<'GHUL'
use Ghul.Pipes

@export()
sum_of_squares(count: int) -> int => 1::count |> map(n => n * n) |> sum()
GHUL
    cat > "$query/main.c" <<'C'
#include "query.h"
#include <stdio.h>

int main(void) { printf("%d\n", sum_of_squares(4)); }
C
    (cd "$query" && dotnet "$cli" build >&2) || fail "ghul build of an object failed"
    check "$("$query/out/main")" "30" "a C program linked with an object"
    if err="$(cd "$query" && dotnet "$cli" run 2>&1)"; then
        fail "expected ghul run of an object to be refused"
    fi
    [[ "$err" == *"query: object cannot be run"* ]] || fail "unexpected message for ghul run of an object: $err"

    sed -i 's|"kind": "object",|"kind": "object", "runs": "out/main", "test": { "snapshots": "tests" },|' "$query/ghul-project.json"
    check "$(cd "$query" && dotnet "$cli" run 2>"$scratch/step.err")" "30" "ghul run of an object that names the program its build links"
    mkdir -p "$query/tests/default"
    echo "30" > "$query/tests/default/run.expected"
    (cd "$query" && dotnet "$cli" test >&2) || fail "ghul test of an object that names the program its build links failed"
    echo "31" > "$query/tests/default/run.expected"
    if (cd "$query" && dotnet "$cli" test >&2); then
        fail "ghul test of an object passed with the wrong output expected"
    fi
    sed -i 's|"out/main"\]|"out/other"]|' "$query/ghul-project.json"
    if err="$(cd "$query" && dotnet "$cli" build 2>&1)"; then
        fail "a build that left an old program where runs names one succeeded"
    fi
    [[ "$err" == *"runs: post-build did not write out/main"* ]] || fail "unexpected message for a program post-build did not write: $err"

    echo "project: --emit asm and --emit ll write a listing to a directory of their own, and build no program..." >&2
    (cd "$adder" && dotnet "$cli" build --emit asm >&2) || fail "ghul build --emit asm failed"
    [[ -s "$adder/out/native-asm/adder.s" ]] || fail "ghul build --emit asm wrote no out/native-asm/adder.s"
    grep -q 'ghul_test_add' "$adder/out/native-asm/adder.s" || fail "the assembly listing does not call the program's native function"
    [[ ! -e "$adder/out/native-asm/adder" ]] || fail "ghul build --emit asm built a program as well as the listing"
    (cd "$adder" && dotnet "$cli" build --emit ll --optimise 3 >&2) || fail "ghul build --emit ll --optimise 3 failed"
    grep -q '^define ' "$adder/out/native-O3-ll/adder.ll" || fail "ghul build --emit ll --optimise 3 wrote no IR to out/native-O3-ll/adder.ll"
    if err="$(cd "$adder" && dotnet "$cli" run --emit asm 2>&1)"; then
        fail "expected ghul run --emit asm to be refused"
    fi
    [[ "$err" == *"--emit: not valid with ghul run"* ]] || fail "unexpected message for ghul run --emit: $err"

    if [[ "$(uname -m)" == x86_64 ]]; then
        echo "project: --code-generator ghul builds and runs a program in a directory of its own, and an older compiler is refused..." >&2
        out="$(cd "$adder" && dotnet "$cli" run --code-generator ghul 2>"$scratch/step.err")" || fail "ghul run --code-generator ghul failed"
        check "$out" "1 + 2 is 3" "native program from the ghul code generator"
        [[ -x "$adder/out/native-ghul/adder" ]] || fail "--code-generator ghul did not use the compiler's own code generator"
        printf '#!/bin/sh\n[ $# = 0 ] && echo "compiler 97.5.0" && exit 0\necho "error: unknown option: --x86-codegen" >&2\nexit 2\n' > "$scratch/older-compiler"
        chmod +x "$scratch/older-compiler"
        touch "$adder/src/main.ghul"
        if err="$(cd "$adder" && dotnet "$cli" run --code-generator ghul --compiler "$scratch/older-compiler" 2>&1)"; then
            fail "expected a compiler without the ghul code generator to be refused"
        fi
        [[ "$err" == *"--code-generator ghul: not supported by compiler 97.5.0; --compiler chose it"* ]] || fail "unexpected message for a compiler without the ghul code generator: $err"
        printf '#!/bin/sh\n[ $# = 0 ] && echo "compiler 97.11.1" && exit 0\necho "error: --x86-codegen needs a statically linked executable" >&2\nexit 2\n' > "$scratch/static-compiler"
        chmod +x "$scratch/static-compiler"
        touch "$adder/src/main.ghul"
        if err="$(cd "$adder" && dotnet "$cli" run --code-generator ghul --compiler "$scratch/static-compiler" 2>&1)"; then
            fail "expected a compiler whose code generator only links statically to be refused"
        fi
        [[ "$err" == *"--code-generator ghul: not supported with link-mode dynamic by compiler 97.11.1; --compiler chose it"* && "$err" != *"--x86-codegen"* ]] || fail "unexpected message for a compiler whose code generator only links statically: $err"
        printf '#!/bin/sh\n[ $# = 0 ] && echo "compiler 99.0.0" && exit 0\necho "error: the x86-64 code generator can'"'"'t compile a function, so this program needs LLVM:" >&2\necho "  f: half precision values" >&2\nexit 1\n' > "$scratch/refusing-compiler"
        chmod +x "$scratch/refusing-compiler"
        touch "$adder/src/main.ghul"
        if err="$(cd "$adder" && dotnet "$cli" run --code-generator ghul --compiler "$scratch/refusing-compiler" 2>&1)"; then
            fail "expected a program the ghul code generator cannot compile to be refused"
        fi
        [[ "$err" == *"f: half precision values"*"pass --code-generator llvm"* ]] || fail "unexpected message for a program the ghul code generator cannot compile: $err"
    fi

    echo "project: native.collector ghul builds and runs a program, and what cannot build one is refused..." >&2
    collected="$scratch/collected"
    mkdir -p "$collected/src"
    echo '{ "name": "collected", "targets": ["native"], "dependencies": { "ghul-runtime": { "version": ">=63.18.0" } }, "native": { "collector": "ghul" } }' > "$collected/ghul-project.json"
    printf 'use default\n\nwrite_line("{1::100000 |> map(n => "{n}".length) |> sum()}")\n' > "$collected/src/main.ghul"
    out="$(cd "$collected" && dotnet "$cli" run --target native 2>"$scratch/step.err")" || fail "ghul run with native.collector ghul failed"
    check "$out" "488895" "native program with the collector written in ghūl"
    if err="$(cd "$collected" && dotnet "$cli" build --target native --code-generator ghul 2>&1)"; then
        fail "expected native.collector ghul to be refused with the ghul code generator"
    fi
    [[ "$err" == *"native.collector: ghul: not valid with"* || "$err" == *"x86-64 Linux only"* ]] || fail "unexpected message for native.collector ghul with the ghul code generator: $err"
    printf '#!/bin/sh\n[ $# = 0 ] && echo "compiler 97.13.0" && exit 0\necho "error: unknown option: --llvm-collector" >&2\nexit 2\n' > "$scratch/collector-compiler"
    chmod +x "$scratch/collector-compiler"
    touch "$collected/src/main.ghul"
    if err="$(cd "$collected" && dotnet "$cli" build --target native --compiler "$scratch/collector-compiler" 2>&1)"; then
        fail "expected a compiler without the ghul collector to be refused"
    fi
    [[ "$err" == *"native.collector: ghul: not supported by compiler 97.13.0; --compiler chose it"* ]] || fail "unexpected message for a compiler without the ghul collector: $err"

    echo "project: a native program links the native object a library it depends on names..." >&2
    native_library="$scratch/native-adder"
    mkdir -p "$native_library/src" "$native_library/native"
    cp "$adder/native/add.o" "$native_library/native/add.o"
    cat > "$native_library/ghul-project.json" <<'JSON'
{
    "name": "native-adder",
    "version": "1.0.0",
    "kind": "library",
    "targets": ["llvm"],
    "llvm": { "link": ["native/add.o"] }
}
JSON
    cat > "$native_library/src/adder.ghul" <<'GHUL'
namespace NativeAdder is
    @extern("", "ghul_test_add")
    add(a: int, b: int) -> int
si
GHUL
    consumer="$scratch/native-consumer"
    mkdir -p "$consumer/src"
    cat > "$consumer/ghul-project.json" <<JSON
{
    "name": "native-consumer",
    "targets": ["native"],
    "dependencies": {
        "ghul-runtime": { "version": ">=0.0.0" },
        "native-adder": { "path": "$native_library" }
    }
}
JSON
    cat > "$consumer/src/main.ghul" <<'GHUL'
IO.Std.write_line("2 + 3 is {NativeAdder.add(2, 3)}")
GHUL
    out="$(cd "$consumer" && dotnet "$cli" run 2>"$scratch/step.err")" || fail "the native program depending on a library with a native object failed to build or run"
    check "$out" "2 + 3 is 5" "native program with a library's native object"

    [[ "$(cat "$scratch/step.err")" != *"renamed"* ]] || fail "a library's old name for the native target was warned about: $(cat "$scratch/step.err")"

    # The native target's old name, llvm, still works everywhere it did. The
    # project builds where it always has, and a run warns once.
    echo "project: a manifest and options that say llvm still build, with one warning..." >&2
    sed 's/\["native"\]/["llvm"]/; s/"native": {/"llvm": {/' "$adder/ghul-project.json" > "$scratch/old-names.json"
    mv "$scratch/old-names.json" "$adder/ghul-project.json"
    rm -rf "${adder:?}/out"
    out="$(cd "$adder" && GHUL_TARGET=llvm dotnet "$cli" run --target llvm 2>"$scratch/step.err")" || fail "a program whose manifest says llvm failed to build or run"
    check "$out" "1 + 2 is 3" "program whose manifest says llvm"
    [[ -d "$adder/out/llvm" && ! -e "$adder/out/native" ]] || fail "a manifest that says llvm did not build into out/llvm: $(ls "$adder/out")"
    [[ "$(grep -c "renamed to native" "$scratch/step.err")" == 1 ]] || fail "expected one warning for the old name llvm: $(cat "$scratch/step.err")"
    sed -i 's/"llvm": {/"native": {}, "llvm": {/' "$adder/ghul-project.json"
    if err="$(cd "$adder" && dotnet "$cli" build 2>&1)"; then
        fail "expected a manifest with an llvm and a native section to be refused"
    fi
    [[ "$err" == *"llvm: renamed to native, which is given too"* ]] || fail "unexpected message for a manifest with both sections: $err"

    # ghul build chooses the target ghul run would. A node too old to run
    # wasm stands in for a machine without Node.js: wasm, listed first, is
    # passed over for native, which builds and runs with what is installed.
    echo "project: ghul build chooses native over wasm without a Node.js that runs it, and wasm with one..." >&2
    both="$scratch/both"
    mkdir -p "$both/src" "$scratch/old-node"
    cat > "$both/ghul-project.json" <<'JSON'
{
    "name": "both",
    "targets": ["wasm", "native"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" } }
}
JSON
    echo 'IO.Std.write_line("both")' > "$both/src/main.ghul"
    printf '#!/bin/sh\necho v10.0.0\n' > "$scratch/old-node/node"
    chmod +x "$scratch/old-node/node"
    err="$(cd "$both" && PATH="$scratch/old-node:$PATH" dotnet "$cli" build 2>&1)" || fail "ghul build without a usable Node.js failed: $err"
    [[ -d "$both/out/native" && ! -e "$both/out/wasm" ]] || fail "ghul build without a usable Node.js did not build for native alone: $(ls "$both/out")"
    [[ "$err" != *"building for"* ]] || fail "ghul build reported passing over wasm, which it can build: $err"
    rm -rf "${both:?}/out"
    (cd "$both" && dotnet "$cli" build >&2) || fail "ghul build with Node.js failed"
    [[ -d "$both/out/wasm" && ! -e "$both/out/native" ]] || fail "ghul build with Node.js did not build for wasm, the first target listed: $(ls "$both/out")"
else
    echo "project: skipping the native link tests: they need Linux and a cc on the PATH" >&2
fi

echo "project: a build runs its own project's commands, and not a library's..." >&2
commands="$scratch/commands"
mkdir -p "$commands/src" "$commands/library"
cat > "$commands/generate.sh" <<'SH'
#!/bin/sh
echo "from generate.sh"
echo "built() -> string => \"built by $1\"" > src/built.ghul
SH
chmod +x "$commands/generate.sh"
cat > "$commands/ghul-project.json" <<'JSON'
{
    "name": "commands",
    "targets": ["wasm"],
    "dependencies": { "ghul-runtime": { "version": ">=0.0.0" }, "helper": { "path": "library" } },
    "pre-build": [["./generate.sh", "a command"]],
    "post-build": [["cp", "out/wasm/commands.wasm", "copied.wasm"]]
}
JSON
echo 'IO.Std.write_line("{built()} {help()}")' > "$commands/src/main.ghul"
cat > "$commands/library/ghul-project.json" <<'JSON'
{
    "name": "helper",
    "kind": "library",
    "targets": ["wasm"],
    "sources": ["*.ghul"],
    "pre-build": [["touch", "ran"]],
    "post-build": [["touch", "ran"]]
}
JSON
echo 'help() -> string => "with help"' > "$commands/library/help.ghul"
out="$(cd "$commands" && dotnet "$cli" run 2>"$scratch/commands.err")" || fail "a project with commands failed: $(cat "$scratch/commands.err")"
check "$out" "built by a command with help" "a program built from a source its command wrote"
grep -q "pre-build: ./generate.sh 'a command'" "$scratch/commands.err" || fail "the command was not shown: $(cat "$scratch/commands.err")"
grep -q "^from generate.sh" "$scratch/commands.err" || fail "the command's output was not shown"
[[ -f "$commands/copied.wasm" ]] || fail "the command after the build did not run"
[[ ! -e "$commands/library/ran" && ! -e "$commands/ran" ]] || fail "a library's commands ran"
sed -i.bak 's/built by/made by/' "$commands/generate.sh"
check "$(cd "$commands" && dotnet "$cli" run 2>"$scratch/step.err")" "made by a command with help" "a second run of a project with commands"

rm -f "$commands/copied.wasm"
printf '#!/bin/sh\nexit 3\n' > "$commands/generate.sh"
if err="$(cd "$commands" && dotnet "$cli" build 2>&1)"; then
    fail "a build whose command failed succeeded: $err"
fi
[[ "$err" == *"pre-build: ./generate.sh failed with exit status 3"* ]] || fail "the failed command was not reported: $err"
[[ ! -e "$commands/copied.wasm" ]] || fail "the commands after a failed one ran"

echo "project: ghul rosetta fetches a part, every part of a task, and the files a part is built from..." >&2
rosetta="$scratch/rosetta"
mkdir -p "$rosetta/tasks/pair/01-one" "$rosetta/tasks/pair/02-two" "$rosetta/tasks/pair/03-three"
echo 'answer() -> int => 42' > "$rosetta/tasks/pair/01-one/shared.ghul"
echo 'IO.Std.write_line("one {answer()}")' > "$rosetta/tasks/pair/01-one/01-one.ghul"
echo 'IO.Std.write_line("two")' > "$rosetta/tasks/pair/02-two/02-two.ghul"
echo 'int query(void) { return 1; }' > "$rosetta/tasks/pair/02-two/query.c"
echo 'IO.Std.write_line("three")' > "$rosetta/tasks/pair/03-three/03-three.ghul"
cat > "$rosetta/index.json" <<'JSON'
{ "tasks": [ { "slug": "pair", "parts": [
    { "id": "pair/01-one", "source": "tasks/pair/01-one/01-one.ghul", "wasm": true,
      "extra_sources": ["tasks/pair/01-one/shared.ghul"] },
    { "id": "pair/02-two", "source": "tasks/pair/02-two/02-two.ghul", "native": true,
      "files": [{ "name": "query.c", "path": "tasks/pair/02-two/query.c" }],
      "pre-build": [["cc", "-c", "query.c"]], "llvm": { "link": ["query.o"] } },
    { "id": "pair/03-three", "source": "tasks/pair/03-three/03-three.ghul" }
] } ] }
JSON

rosetta_fetch() {
    (cd "$rosetta" && GHUL_ROSETTA_INDEX="file://$rosetta/index.json" GHUL_ROSETTA_REPOSITORY="file://$rosetta" dotnet "$cli" rosetta "$@" 2>&1)
}

out="$(rosetta_fetch pair/01-one)" || fail "ghul rosetta of one part failed: $out"
check "$(cd "$rosetta/pair-01-one" && dotnet "$cli" run)" "one 42" "a fetched part built from two sources"

out="$(rosetta_fetch pair)" || fail "ghul rosetta of every part failed: $out"
[[ "$out" == *"pair/03-three: builds only for .NET: https://github.com/"*"/tasks/pair/03-three/03-three.ghul"* ]] || fail "a part that builds only for .NET was not reported: $out"
[[ "$out" == *"pair/02-two: building it runs: cc -c query.c"* ]] || fail "the commands a part is built with were not reported: $out"
[[ ! -e "$rosetta/pair/02-two/query.o" ]] || fail "fetching a part ran its build commands"
if [[ "$(uname -s)" == Linux ]] && command -v cc >/dev/null; then
    check "$(cd "$rosetta/pair/02-two" && dotnet "$cli" run)" "two" "a fetched part with a command before its build"
fi
grep -q '"collection"' "$rosetta/pair/ghul-project.json" || fail "the fetched task is not a collection"
[[ -f "$rosetta/pair/02-two/query.c" && ! -e "$rosetta/pair/03-three" ]] || fail "the fetched task holds the wrong files: $(find "$rosetta/pair" -type f)"
check "$(cd "$rosetta/pair/01-one" && dotnet "$cli" run)" "one 42" "a part of a fetched task"

if out="$(rosetta_fetch pair/03-three)"; then
    fail "ghul rosetta of a part that builds only for .NET succeeded: $out"
fi
[[ ! -e "$rosetta/pair-03-three" ]] || fail "a part that builds only for .NET left a directory behind"

echo "project: the programs under tests/projects build and print what they should, for each target they list..." >&2
# The runner takes its build from a configuration; this one names the CLI
# just built, which only this script knows the path of. Each project is built
# for every target here that its manifest lists; native links with a cc.
if [[ "$(uname -s)" == Linux ]] && command -v cc >/dev/null; then
    build_targets='["dotnet", "wasm", "native"]'
else
    build_targets='["dotnet", "wasm"]'
fi
cat > "$config" <<JSON
{
    "default": "cli",
    "configurations": {
        "cli": { "build": "ghul-cli", "ghul": "dotnet $cli", "build_targets": $build_targets }
    }
}
JSON
(cd "$repo_root" && dotnet tool restore >/dev/null && dotnet ghul-test tests/projects) >&2 \
    || fail "a project under tests/projects failed"

echo "project: all checks passed" >&2
