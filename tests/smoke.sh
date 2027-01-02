#!/usr/bin/env bash
# End-to-end test of the built ghul CLI, driving it exactly as an installed
# tool would run: pointed at a real .ghul script under a scratch HOME, with
# no pre-installed ghul.compiler, so the first invocation exercises the
# install-on-demand path and the second exercises the cache.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

dotnet build -nologo -c Debug "$repo_root/cli/ghul-cli.ghulproj" -o "$scratch/build" >&2
cli="$scratch/build/ghul-cli.dll"

export HOME="$scratch/home"
mkdir -p "$HOME"

script="$scratch/greet.ghul"
cat > "$script" <<'GHUL'
#!/usr/bin/env ghul

entry(args: string[]) is
    IO.Std.write_line("hello, {if args.count > 0 then args[0] else "world" fi}");
si
GHUL

# Runs what `ghul compile` printed: node runs a wasm build's loader, and a
# native build is the executable itself.
run_built() {
    if [[ "$1" == *.mjs || "$1" == *.js ]]; then
        node "$1"
    else
        "$1"
    fi
}

check() {
    local got="$1" want="$2" label="$3"
    if [[ "$got" != "$want" ]]; then
        echo "smoke: $label: expected '$want', got '$got'" >&2
        exit 1
    fi
}

echo "smoke: first run (install + compile)..." >&2
out="$(dotnet "$cli" "$script" world)"
check "$out" "hello, world" "first run output"

# Runs the tool with no way out to the network: HTTP goes to a proxy that
# isn't there, and git records that it was started and fails.
mkdir -p "$scratch/no-git"
printf '#!/bin/sh\necho "git $*" >> "%s"\nexit 1\n' "$scratch/git-calls" > "$scratch/no-git/git"
chmod +x "$scratch/no-git/git"
offline() {
    PATH="$scratch/no-git:$PATH" HTTPS_PROXY=http://127.0.0.1:1 HTTP_PROXY=http://127.0.0.1:1 \
        dotnet "$cli" "$@"
}
check_no_git() {
    if [[ -e "$scratch/git-calls" ]]; then
        echo "smoke: $1 started git:" >&2
        cat "$scratch/git-calls" >&2
        exit 1
    fi
}

echo "smoke: second run (cache hit) builds nothing and uses no git, network or compiler..." >&2
cache_dir="$HOME/.cache/ghul-cli"
touch "$scratch/before-second-run"
mv "$cache_dir/compilers" "$scratch/compilers-aside"
out="$(offline "$script" again)"
mv "$scratch/compilers-aside" "$cache_dir/compilers"
check "$out" "hello, again" "second run output"
check_no_git "a cached run"
written="$(find "$cache_dir" -newer "$scratch/before-second-run" -type f)"
if [[ -n "$written" ]]; then
    echo "smoke: the second run wrote to the cache, so it wasn't a cache hit:" >&2
    echo "$written" >&2
    exit 1
fi

echo "smoke: an edited script builds offline with what is on the machine..." >&2
edited="$scratch/edited.ghul"
sed 's/hello, /edited, /' "$script" > "$edited"
out="$(offline "$edited" offline)"
check "$out" "edited, offline" "edited script output"
check_no_git "building an edited script"

echo "smoke: a script's compile errors name the path it was given as..." >&2
printf 'let x: int = "a"\n' > "$scratch/broken.ghul"
for given in broken.ghul ./broken.ghul "$scratch/broken.ghul" -; do
    named="$given"
    [[ "$given" != "-" ]] || named="stdin"
    if err="$(cd "$scratch" && offline "$given" 2>&1 < broken.ghul)"; then
        echo "smoke: expected a non-zero exit for a script that doesn't compile" >&2
        exit 1
    fi
    if [[ "$err" != "$named: 1,"* || "$err" == *"/scripts/"* ]]; then
        echo "smoke: expected the error to start '$named: 1,', got: $err" >&2
        exit 1
    fi
done

echo "smoke: a script's failed assert and backtrace name the user's file, and no path..." >&2
printf 'use default\n\nassert args.count > 5\n' > "$scratch/first.ghul"
cp "$scratch/first.ghul" "$scratch/second.ghul"
for given in first.ghul "$scratch/second.ghul" -; do
    named="$(basename "$given")"
    [[ "$given" != "-" ]] || named="stdin.ghul"
    if err="$(cd "$scratch" && offline "$given" 2>&1 < first.ghul)"; then
        echo "smoke: expected a non-zero exit for a failed assert" >&2
        exit 1
    fi
    if [[ "$err" != *": $named 3,"* || "$err" == *"script.ghul"* || "$err" == *"$scratch"* ]]; then
        echo "smoke: expected the assert to name '$named', got: $err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul update' under .NET names the dotnet tool command..." >&2
update_out="$(dotnet "$cli" update 2>&1)" || {
    echo "smoke: 'ghul update' under .NET exited non-zero: $update_out" >&2
    exit 1
}
if ! grep -q "dotnet tool update -g ghul.cli" <<< "$update_out"; then
    echo "smoke: expected 'ghul update' under .NET to name the dotnet tool command, got: $update_out" >&2
    exit 1
fi

echo "smoke: missing script reports an error..." >&2
if dotnet "$cli" "$scratch/does-not-exist.ghul" 2>/dev/null; then
    echo "smoke: expected a non-zero exit for a missing script" >&2
    exit 1
fi

# Deliberately distinct content from every other script in this file: a
# copy of already-compiled content would let a cache hit paper over a
# broken compile path for the extensionless file itself, which is exactly
# how a prior version of this feature shipped broken - ghul.compiler's own
# argument parser only recognises a `.ghul` path, so an unrecognised
# extensionless argument was silently ignored and failed with "no entry
# point declared", but that never showed up here because this test reused
# $script's content and so always hit an already-compiled cache entry.
echo "smoke: extensionless executable script with a shebang runs by default..." >&2
noext="$scratch/greet-shebang"
cat > "$noext" <<'GHUL'
#!/usr/bin/env ghul

entry(args: string[]) is
    IO.Std.write_line("shebang, {if args.count > 0 then args[0] else "world" fi}");
si
GHUL
chmod +x "$noext"
out="$(dotnet "$cli" "$noext" no-extension)"
check "$out" "shebang, no-extension" "extensionless shebang script output"

echo "smoke: extensionless non-executable file is refused without 'run'..." >&2
plain="$scratch/greet-plain"
cp "$noext" "$plain"
chmod -x "$plain"
if dotnet "$cli" "$plain" 2>/dev/null; then
    echo "smoke: expected a non-zero exit for a non-executable, extensionless file" >&2
    exit 1
fi

echo "smoke: 'ghul run' forces the same file to run..." >&2
out="$(dotnet "$cli" run "$plain" forced)"
check "$out" "shebang, forced" "'ghul run' output"

echo "smoke: 'ghul compile' builds the script as a run would and prints only the path to what runs..." >&2
compile_script="$scratch/compile-me.ghul"
cat > "$compile_script" <<'GHUL'
entry() is
    IO.Std.write_line("compiled");
si
GHUL
compiled_path="$(dotnet "$cli" compile "$compile_script")"
if [[ ! -f "$compiled_path" ]]; then
    echo "smoke: 'ghul compile' printed '$compiled_path', which is not a file" >&2
    exit 1
fi
out="$(run_built "$compiled_path")"
check "$out" "compiled" "output of what 'ghul compile' built"

echo "smoke: 'ghul install-compiler' with no version looks for the latest..." >&2
out="$(dotnet "$cli" install-compiler 2>&1)"
if [[ "$out" != *"already installed"* && "$out" != *" installed"* ]]; then
    echo "smoke: expected 'ghul install-compiler' to report the latest compiler installed, got: $out" >&2
    exit 1
fi
if grep -qv '^ghul: ' <<< "$out"; then
    echo "smoke: expected every line of 'ghul install-compiler' to begin 'ghul: ', got: $out" >&2
    exit 1
fi

echo "smoke: 'ghul version' reports both versions on stdout..." >&2
out="$(dotnet "$cli" version)"
if [[ "$out" != ghul\ * ]] || [[ "$out" != *ghul.compiler* ]]; then
    echo "smoke: expected 'ghul version' to report a ghul version and a ghul.compiler version, got: $out" >&2
    exit 1
fi

echo "smoke: a lone '-' runs a script read from stdin..." >&2
out="$(echo 'entry() is IO.Std.write_line("from stdin"); si' | dotnet "$cli" -)"
check "$out" "from stdin" "stdin script output"

echo "smoke: 'ghul compile -' compiles stdin and prints only its path..." >&2
compiled_from_stdin="$(echo 'entry() is IO.Std.write_line("compiled from stdin"); si' | dotnet "$cli" compile -)"
if [[ ! -f "$compiled_from_stdin" ]]; then
    echo "smoke: 'ghul compile -' printed '$compiled_from_stdin', which is not a file" >&2
    exit 1
fi
out="$(run_built "$compiled_from_stdin")"
check "$out" "compiled from stdin" "output of what 'ghul compile -' built"

echo "smoke: '--' lets a file literally named 'run' be run by default..." >&2
literal_run="$scratch/run"
cat > "$literal_run" <<'GHUL'
#!/usr/bin/env ghul

entry() is
    IO.Std.write_line("literally named run");
si
GHUL
chmod +x "$literal_run"
out="$(cd "$scratch" && dotnet "$cli" -- run)"
check "$out" "literally named run" "'ghul -- run' output"

echo "smoke: '--' also lets a file literally named 'version' be run by default..." >&2
literal_version="$scratch/version"
cat > "$literal_version" <<'GHUL'
#!/usr/bin/env ghul

entry() is
    IO.Std.write_line("literally named version");
si
GHUL
chmod +x "$literal_version"
out="$(cd "$scratch" && dotnet "$cli" -- version)"
check "$out" "literally named version" "'ghul -- version' output"

echo "smoke: '--no-cache' recompiles instead of serving a stale-looking entry..." >&2
no_cache_script="$scratch/no-cache-me.ghul"
cat > "$no_cache_script" <<'GHUL'
entry() is
    IO.Std.write_line("first version");
si
GHUL
out="$(dotnet "$cli" "$no_cache_script")"
check "$out" "first version" "first --no-cache run output"
cat > "$no_cache_script" <<'GHUL'
entry() is
    IO.Std.write_line("second version");
si
GHUL
out="$(dotnet "$cli" --no-cache "$no_cache_script")"
check "$out" "second version" "second --no-cache run output"

# '--no-cache' is documented as valid both before everything and right
# after the verb - the second form is the one that regressed silently
# behind a review finding rather than this test, so it gets its own case.
echo "smoke: '--no-cache' also works placed after the verb..." >&2
cat > "$no_cache_script" <<'GHUL'
entry() is
    IO.Std.write_line("third version");
si
GHUL
out="$(dotnet "$cli" run --no-cache "$no_cache_script")"
check "$out" "third version" "'ghul run --no-cache' output"
cat > "$no_cache_script" <<'GHUL'
entry() is
    IO.Std.write_line("fourth version");
si
GHUL
compiled_no_cache="$(dotnet "$cli" compile --no-cache "$no_cache_script")"
out="$(run_built "$compiled_no_cache")"
check "$out" "fourth version" "'ghul compile --no-cache' output"

# `ghul update` leaves this mark when it brings in something scripts are built
# with; there is nothing newer to bring in here, so the test leaves it.
echo "smoke: a script is compiled again once after an update..." >&2
stamp() { stat -c %Y "$compiled_no_cache" 2>/dev/null || stat -f %m "$compiled_no_cache"; }
before="$(stamp)"
dotnet "$cli" run "$no_cache_script" > /dev/null
[[ "$(stamp)" == "$before" ]] || { echo "smoke: an unchanged script was compiled again without an update" >&2; exit 1; }
sleep 1
echo "an update" > "$HOME/.cache/ghul-cli/scripts/.last-update"
out="$(dotnet "$cli" run "$no_cache_script")"
check "$out" "fourth version" "the first run after an update"
after="$(stamp)"
[[ "$after" != "$before" ]] || { echo "smoke: a script was not compiled again after an update" >&2; exit 1; }
dotnet "$cli" run "$no_cache_script" > /dev/null
[[ "$(stamp)" == "$after" ]] || { echo "smoke: a script was compiled again twice after one update" >&2; exit 1; }

echo "smoke: 'ghul cache clear' empties the whole cache..." >&2
cache_home="$HOME/.cache/ghul-cli"
if [[ ! -d "$cache_home/scripts" ]]; then
    echo "smoke: expected a populated script cache at $cache_home/scripts before clearing" >&2
    exit 1
fi
# The compilers went in with it: nothing is installed, so a clear takes them
# too and the next build fetches them again.
if [[ ! -d "$cache_home/compilers" ]]; then
    echo "smoke: expected the fetched compiler under $cache_home/compilers before clearing" >&2
    exit 1
fi
dotnet "$cli" cache clear >&2
if [[ -d "$cache_home" ]]; then
    echo "smoke: expected $cache_home to be gone after 'ghul cache clear'" >&2
    exit 1
fi
out="$(dotnet "$cli" "$script" world)"
check "$out" "hello, world" "run after 'ghul cache clear'"

echo "smoke: concurrent runs of a brand-new script all succeed..." >&2
concurrent_script="$scratch/concurrent.ghul"
cat > "$concurrent_script" <<'GHUL'
entry() is
    IO.Std.write_line("ok");
si
GHUL
pids=()
outs_dir="$scratch/concurrent-out"
mkdir -p "$outs_dir"
for i in 1 2 3 4 5 6; do
    (dotnet "$cli" "$concurrent_script" > "$outs_dir/$i.out" 2> "$outs_dir/$i.err") &
    pids+=($!)
done
fail=0
for i in "${!pids[@]}"; do
    if ! wait "${pids[$i]}"; then
        echo "smoke: concurrent run $((i + 1)) exited non-zero:" >&2
        cat "$outs_dir/$((i + 1)).err" >&2
        fail=1
    fi
done
if (( fail )); then
    exit 1
fi
for i in 1 2 3 4 5 6; do
    check "$(cat "$outs_dir/$i.out")" "ok" "concurrent run $i output"
done

echo "smoke: concurrent 'ghul install-compiler' on a fresh HOME all succeed and agree..." >&2
fresh_home="$scratch/fresh-home"
mkdir -p "$fresh_home"
pids=()
install_outs="$scratch/install-out"
mkdir -p "$install_outs"
for i in 1 2 3; do
    (HOME="$fresh_home" dotnet "$cli" install-compiler > "$install_outs/$i.out" 2> "$install_outs/$i.err") &
    pids+=($!)
done
fail=0
for i in "${!pids[@]}"; do
    if ! wait "${pids[$i]}"; then
        echo "smoke: concurrent install $((i + 1)) exited non-zero:" >&2
        cat "$install_outs/$((i + 1)).err" >&2
        fail=1
    fi
done
if (( fail )); then
    exit 1
fi
# The compilers live in the cache beside the script cache, since nothing is
# installed - a manifest names the version and the tool fetches it - one
# directory per host, holding one directory per version.
compilers="$fresh_home/.cache/ghul-cli/compilers"
installed_versions="$(ls -d "$compilers"/*/*/ 2>/dev/null | wc -l)"
if [[ "$installed_versions" != "1" ]]; then
    echo "smoke: expected exactly one compiler version after concurrent installs, found $installed_versions under $compilers" >&2
    ls -d "$compilers"/*/*/ >&2
    cat "$install_outs"/*.err >&2
    exit 1
fi

echo "smoke: 'ghul repl' carries definitions and state from one cell to the next..." >&2
repl_in="$scratch/repl-in.txt"
cat > "$repl_in" <<'REPL'
use Collections.LIST
use IO.Std.write_line
let x = 41
let names mut = LIST[string]()
names.add("first")
inc(n: int) -> int => n + 1
class POINT(px: int, py: int) is sum() -> int => px + py; si
write_line("cell1: x is {x}")

use IO.Std.write_line
let x = "now a string"
inc(n: int) -> int => n + 100
names.add("second")

use IO.Std.write_line
write_line("{x} {inc(1)} {POINT(3, 4).sum()} {names.count}")

:quit
REPL
repl_out="$(dotnet "$cli" repl < "$repl_in" 2>"$scratch/repl.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl.err" >&2
    exit 1
}
# A redefined variable and function take effect for later cells, while the
# list declared in the first and added to in the second keeps both entries.
for expected in "cell1: x is 41" "now a string 101 7 2"; do
    if [[ "$repl_out" != *"$expected"* ]]; then
        echo "smoke: expected the repl to print '$expected', got:" >&2
        echo "$repl_out" >&2
        cat "$scratch/repl.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl' finishes in a later cell what an earlier cell started, on both hosts..." >&2
# Each future starts inside Concurrency.run, so it resumes on the event loop
# of the thread that ran its cell, and completes only if a later cell runs on
# that thread too.
later_cells='later(n: int) -> Concurrency.Future[int] is await Concurrency.sleep(100); return n si
fill(c: Concurrency.Completer[int]) -> Concurrency.Future is await Concurrency.sleep(100); c.try_set_result(9) si
start_fill(c: Concurrency.Completer[int]) -> Concurrency.Future is Concurrency.detach(fill(c)) si
let timer = Concurrency.run(() => Concurrency.Future.from_result(later(7)))
let filled = Concurrency.Completer[int]()
Concurrency.run(() => start_fill(filled))'
later_check='Concurrency.run(() => (await Concurrency.sleep(1000); "timer {timer.is_completed}, detached {filled.task.is_completed}"))'
# A native cell can't start the thread Process needs yet, so only .NET
# waits for a child started in an earlier cell.
later_child='let child = Concurrency.run(() => Process.start(Process.Command("sleep", ["0.3"])))!'
for target in dotnet native; do
    {
        echo "$later_cells"
        if [ "$target" = dotnet ]; then echo "$later_child"; fi
        echo "$later_check"
        if [ "$target" = dotnet ]; then echo 'Concurrency.run(() => child.wait(2000))'; fi
    } > "$scratch/repl-later.txt"
    dotnet "$cli" repl --target "$target" < "$scratch/repl-later.txt" > "$scratch/repl-later.out" 2> "$scratch/repl-later.err" || {
        echo "smoke: ghul repl --target $target exited non-zero:" >&2
        cat "$scratch/repl-later.out" "$scratch/repl-later.err" >&2
        exit 1
    }
    if ! grep -q "string: timer true, detached true" "$scratch/repl-later.out" \
        || { [ "$target" = dotnet ] && ! grep -q "int?: 0" "$scratch/repl-later.out"; }; then
        echo "smoke: ghul repl --target $target didn't finish what an earlier cell started:" >&2
        cat "$scratch/repl-later.out" "$scratch/repl-later.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl' refuses a namespace and keeps the names before it, on both hosts..." >&2
for target in dotnet native; do
    printf 'let kept = 41\n\nnamespace Other is f() -> int => 5; si\n\nkept + 1\n' > "$scratch/repl-namespace.txt"
    dotnet "$cli" repl --target "$target" < "$scratch/repl-namespace.txt" > "$scratch/repl-namespace.out" 2>&1 || {
        echo "smoke: ghul repl --target $target exited non-zero:" >&2
        cat "$scratch/repl-namespace.out" >&2
        exit 1
    }
    if ! grep -q "cell-2: 1,1..1,16: error: namespaces aren't supported in the REPL" "$scratch/repl-namespace.out" \
        || ! grep -q "int: 42" "$scratch/repl-namespace.out" || grep -q "session prelude" "$scratch/repl-namespace.out"; then
        echo "smoke: ghul repl --target $target didn't refuse a namespace and keep the earlier names:" >&2
        cat "$scratch/repl-namespace.out" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl' shows the value a submission ends on..." >&2
repl_values_in="$scratch/repl-values-in.txt"
cat > "$repl_values_in" <<'REPL'
41

"now a string"

(left = 3, right = 4)

Collections.LIST[int]([1, 2, 3])

let held = 7

IO.Std.write_line("printed")

:types off
42

:quit
REPL
repl_values_out="$(dotnet "$cli" repl < "$repl_values_in" 2>"$scratch/repl-values.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl-values.err" >&2
    exit 1
}
# A collection shows what is in it; a submission ending on a statement shows
# nothing, so `let held = 7` and the write_line contribute no value line.
for expected in "41" "now a string" "(3, 4)" "[1, 2, 3]" "printed"; do
    if [[ "$repl_values_out" != *"$expected"* ]]; then
        echo "smoke: expected the repl to show '$expected', got:" >&2
        echo "$repl_values_out" >&2
        exit 1
    fi
done
if [[ "$repl_values_out" == *"held"* ]]; then
    echo "smoke: a submission ending on a let should show nothing, got:" >&2
    echo "$repl_values_out" >&2
    exit 1
fi
# Each value follows the type of the expression the submission ended on,
# until `:types off`.
for expected in "int: 41" "(left: int, right: int): (3, 4)" "LIST[int]: [1, 2, 3]" "42"; do
    if [[ "$repl_values_out" != *"$expected"* ]]; then
        echo "smoke: expected the repl to show '$expected', got:" >&2
        echo "$repl_values_out" >&2
        exit 1
    fi
done
if [[ "$repl_values_out" == *"int: 42"* ]]; then
    echo "smoke: after :types off a value should show without its type, got:" >&2
    echo "$repl_values_out" >&2
    exit 1
fi

echo "smoke: 'ghul repl --target native' shows each value with its type..." >&2
repl_native_in="$scratch/repl-native-in.txt"
cat > "$repl_native_in" <<'REPL'
double_of(n: int) -> int => n * 2
let xs = [3, 1, 2]
xs
xs |> map(double_of)
(1, "a", 2.5)
let name: string? = null
name
write_line("printed")
"text"
:types off
double_of(21)
REPL
cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > ARRAY[int]: [3, 1, 2]
> int{}: [6, 2, 4]
> (int, string, double): (1, "a", 2.5)
> > > printed
> string: text
> types off
> 42
>
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") "$scratch/repl-native-expected.txt" >&2; then
    echo "smoke: ghul repl --target native showed something else (< shown, > expected)" >&2
    cat "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl --target native' gives the types of the latest definitions..." >&2
cat > "$repl_native_in" <<'REPL'
struct PAIR(left: int public, right: int public)
struct PAIR(first: string public)
let q = PAIR("a")
f(n: int) -> int => n
f(n: int) -> string => "s{n}"
:type q.first
:type f(1)
:complete q.l
REPL
cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > > > > string
> string
> >
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero after a cell redefined a function:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") "$scratch/repl-native-expected.txt" >&2; then
    echo "smoke: ghul repl --target native used an earlier definition (< shown, > expected)" >&2
    cat "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl --target native' can reflect on a type marked @reflected(), in the first cell and a later one..." >&2
cat > "$repl_native_in" <<'REPL'
@reflected() class PET(name: string public, age: int public)
(typeof PET).get_properties() |> map(p => p.name) |> join(" ")
@reflected() class TOY(color: string public)
(typeof TOY).get_properties() |> map(p => p.name) |> join(" ")
REPL
cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > string: name age
> > string: color
>
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero after a cell reflected on a type:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") "$scratch/repl-native-expected.txt" >&2; then
    echo "smoke: ghul repl --target native didn't describe a type marked @reflected() (< shown, > expected)" >&2
    cat "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl --target native' ends with the status a cell gives exit..." >&2
cat > "$repl_native_in" <<'REPL'
let x = 5
exit(3)
x
REPL
status=0
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || status=$?
if [ "$status" -ne 3 ] || grep -q "int: 5" "$scratch/repl-native.out"; then
    echo "smoke: ghul repl --target native exited $status, not 3, after a cell called exit(3):" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl --target native' goes back to the cell before one that crashes, and a cell can start a thread..." >&2
cat > "$repl_native_in" <<'REPL'
let x = 5
deep(n: int) -> int => deep(n + 1) + 1
let y = [1, 2, 3] |> LIST()
deep(0)
y.count + x
Concurrency.start(() -> int => 41).join() + 1
x
REPL
cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > > > int: 8
> int: 42
> int: 5
>
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero after a cell crashed:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") "$scratch/repl-native-expected.txt" >&2 \
    || ! grep -q "the cell crashed, with signal 11; the session is back to how it was after cell 3" "$scratch/repl-native.err"; then
    echo "smoke: ghul repl --target native did not go back after a crash (< shown, > expected)" >&2
    cat "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: a native REPL cell can use Net and Process, which start a thread of their own..." >&2
cat > "$repl_native_in" <<'REPL'
exchange(listener: Net.Tcp.Listener) -> Concurrency.Future[string?] is let client = await Net.Tcp.connect(listener.endpoint)!; let server = await listener.accept()!; await client.send_line("over the loopback")!; let line = await server.receive_line()!; client.close(); server.close(); return line si
let listener = Concurrency.run(() => Net.Tcp.listen(Net.Endpoint(Net.Address.LOOPBACK, 0)))!
"net: {Concurrency.run(() => exchange(listener))}"
let child = Concurrency.run(() => Process.start(Process.Command("sh", ["-c", "exit 3"])))!
"process: {Concurrency.run(() => child.wait(5000))}"
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero in cells that use Net and Process:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
# The thread Net starts keeps running, so the session says once that it
# can't go back past that cell.
if ! grep -q "string: net: over the loopback" "$scratch/repl-native.out" \
    || ! grep -q "string: process: 3" "$scratch/repl-native.out" \
    || ! grep -q "a thread is still running after cell 3" "$scratch/repl-native.err"; then
    echo "smoke: ghul repl --target native didn't run cells that use Net and Process:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: nothing a native REPL session started outlives it, however the REPL ends mid-cell..." >&2
# Each session runs under a terminal from script(1), with bash as the session
# leader, and carries a marker in its environment that everything it starts
# inherits: the compiler and the cell host's supervisor, worker and
# checkpoints. It is ended by SIGTERM or SIGKILL to the REPL while a cell
# spins. A shell that lives on after the REPL, as an interactive one does,
# matters: a session leader that ends hangs up its terminal, and that alone
# would end the host processes. Each way takes about a minute, so only these
# two run here; ghul-llvm's cell-smoke ends the cell host itself by SIGKILL,
# SIGTERM, SIGHUP and its output reader going away.
session_pids() {
    { grep -lzx "GHUL_SMOKE_SESSION=$1" /proc/[0-9]*/environ || true; } 2>/dev/null | cut -d/ -f3
}
for way in TERM KILL; do
    marker="orphans-${way}-$$"
    session_in="$scratch/orphans-${way}.in"
    mkfifo "$session_in"
    exec 6<>"$session_in"
    GHUL_SMOKE_SESSION="$marker" SHELL=/bin/bash \
        script -qfec "dotnet '$cli' repl --target native; sleep 60" /dev/null < "$session_in" > "$scratch/orphans-${way}.out" 2>&1 &
    terminal=$!
    sleep 5
    printf 'let spin mut = 0; while true do spin = spin + 1 od\r' >&6
    # Until the cell is running: a host process of the session is on a CPU.
    repl=""
    for _ in $(seq 1 120); do
        for pid in $(session_pids "$marker"); do
            if grep -q "ghul-host" "/proc/$pid/cmdline" 2>/dev/null \
                && [ "$(cut -d' ' -f3 "/proc/$pid/stat" 2>/dev/null)" = R ]; then
                repl=running
            fi
        done
        [ -n "$repl" ] && break
        sleep 0.5
    done
    shell_pid=$(pgrep -P "$terminal" | head -1)
    repl_pid=$(pgrep -P "$shell_pid" -f "repl --target native" | head -1)
    kill -"$way" "$repl_pid"
    left=""
    for _ in $(seq 1 20); do
        left=$(session_pids "$marker" | grep -vx -e "$terminal" -e "$shell_pid" -e "$(pgrep -P "$shell_pid" -x sleep)" || true)
        [ -z "$left" ] && break
        sleep 0.5
    done
    # Described before the shell is ended: its ending hangs up the terminal,
    # which would take what is left with it.
    described=""
    for pid in $left; do
        described="$described  $pid $({ tr '\0' ' ' < "/proc/$pid/cmdline"; } 2>/dev/null | cut -c1-160)"$'\n'
    done
    kill -KILL $left "$terminal" "$shell_pid" 2>/dev/null || true
    exec 6>&-
    { wait "$terminal" || true; } 2>/dev/null
    if [ -n "$left" ]; then
        echo "smoke: processes of a native REPL session ended by $way were left:" >&2
        printf '%s' "$described" >&2
        exit 1
    fi
done

echo "smoke: the native REPL's cells stay numbered: ':change N', ':redo N', ':replay N' and ':cells'..." >&2
cat > "$repl_native_in" <<'REPL'
let x = 1
let x = x + 10
x
let x = 100
:change 2
let x = x + 20
x
:replay 2
x
:redo 3
:change 1
let x = 2
:replay 2
:cells
REPL
cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > int: 11
> > > > int: 120
> ghul: the session is back to how it was before cell 2
2> let x = x + 20
3> x
int: 21
4> let x = 100
5> x
int: 100
> int: 100
> 3> x
int: 100
> > > ghul: the state from before cell 2 wasn't kept; the session is back to how it was when it started, and cell 1 runs again first
1> let x = 2
2> let x = x + 20
3> x
int: 22
4> let x = 100
5> x
int: 100
6> x
int: 100
> 1  ok          let x = 2  (edited)
2  ok          let x = x + 20  (edited)
3  ok          x
4  ok          let x = 100
5  ok          x
6  ok          x
> 
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero in the notebook scenario:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") <(sed 's/ *$//' "$scratch/repl-native-expected.txt") >&2; then
    echo "smoke: the native notebook scenario showed something else (< shown, > expected)" >&2
    cat "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: on .NET too, ':change N' replaces cell N in place and ':redo N' runs it as it stands..." >&2
repl_notebook_in="$scratch/repl-notebook-in.txt"
cat > "$repl_notebook_in" <<'REPL'
let x = 1
x
:change 1
let x = 5
:redo 2
:replay 1
REPL
cat > "$scratch/repl-notebook-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > int: 1
> > > 2> x
int: 5
> :replay needs the native REPL; :redo 1.. runs the cells again on top of this session
> 
REPL
dotnet "$cli" repl < "$repl_notebook_in" > "$scratch/repl-notebook.out" 2> "$scratch/repl-notebook.err" || {
    echo "smoke: ghul repl exited non-zero in the notebook scenario:" >&2
    cat "$scratch/repl-notebook.out" "$scratch/repl-notebook.err" >&2
    exit 1
}
if ! diff <(sed 's/ *$//' "$scratch/repl-notebook.out") <(sed 's/ *$//' "$scratch/repl-notebook-expected.txt") >&2; then
    echo "smoke: the .NET notebook scenario showed something else (< shown, > expected)" >&2
    cat "$scratch/repl-notebook.err" >&2
    exit 1
fi

echo "smoke: '\`N' is the value cell N ended on, on both hosts..." >&2
# Cell 2 keeps no value, so cell 4 fails; cell 6's own '`5' hides cell 5's
# value. After ':change 1', '`1' is the edited cell's value.
repl_cell_value_in="$scratch/repl-cell-value-in.txt"
cat > "$repl_cell_value_in" <<'REPL'
20
let held = 5
`1 * 2
`2
"five"
let `5 = "mine"
`5
:change 1
30
REPL
for target in dotnet native; do
    {
        cat "$repl_cell_value_in"
        if [ "$target" = dotnet ]; then echo ':redo 3'; else echo ':replay 3'; fi
    } > "$scratch/repl-cell-value.txt"
    dotnet "$cli" repl --target "$target" < "$scratch/repl-cell-value.txt" > "$scratch/repl-cell-value.out" 2> "$scratch/repl-cell-value.err" || {
        echo "smoke: ghul repl --target $target exited non-zero in the cell value scenario:" >&2
        cat "$scratch/repl-cell-value.out" "$scratch/repl-cell-value.err" >&2
        exit 1
    }
    for expected in "int: 40" "string: mine" "int: 60"; do
        if ! grep -q "$expected" "$scratch/repl-cell-value.out"; then
            echo "smoke: ghul repl --target $target didn't show '$expected' in the cell value scenario:" >&2
            cat "$scratch/repl-cell-value.out" "$scratch/repl-cell-value.err" >&2
            exit 1
        fi
    done
    if ! grep -q '`2' "$scratch/repl-cell-value.err"; then
        echo "smoke: ghul repl --target $target: '\`2' should be an error, since cell 2 kept no value:" >&2
        cat "$scratch/repl-cell-value.out" "$scratch/repl-cell-value.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl --target native' keeps each cell's value across a crash..." >&2
cat > "$repl_native_in" <<'REPL'
7
deep(n: int) -> int => deep(n + 1) + 1
deep(0)
`1 + 1
REPL
dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
    echo "smoke: ghul repl --target native exited non-zero after a cell crashed:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
}
if ! grep -q "int: 8" "$scratch/repl-native.out"; then
    echo "smoke: ghul repl --target native lost cell 1's value after a crash:" >&2
    cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
    exit 1
fi

echo "smoke: a function redefined in a later cell replaces it going forward, on both hosts..." >&2
repl_redefine_in="$scratch/repl-redefine-in.txt"
cat > "$repl_redefine_in" <<'REPL'
f(x: int) -> int => 1
g() -> int => f(0)
f(0)
f(x: int) -> int => 2
f(0)
g()
h(n) => n + 1
k() -> int => h(0)
h(n) => n + 100
h(0)
k()
REPL
# Later cells call the newest definition, whether its signature is written
# or inferred; a caller compiled in an earlier cell keeps the definition it
# was compiled against.
cat > "$scratch/repl-redefine-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > int: 1
> > int: 2
> int: 1
> > > > int: 100
> int: 1
>
REPL
for target in dotnet native; do
    dotnet "$cli" repl --target "$target" < "$repl_redefine_in" > "$scratch/repl-redefine.out" 2> "$scratch/repl-redefine.err" || {
        echo "smoke: ghul repl --target $target exited non-zero:" >&2
        cat "$scratch/repl-redefine.out" "$scratch/repl-redefine.err" >&2
        exit 1
    }
    if ! diff <(sed 's/ *$//' "$scratch/repl-redefine.out" | sed '/^$/d') "$scratch/repl-redefine-expected.txt" >&2; then
        echo "smoke: ghul repl --target $target did not replace a redefined function going forward (< shown, > expected)" >&2
        cat "$scratch/repl-redefine.err" >&2
        exit 1
    fi
done

echo "smoke: a later cell's function taking other arguments is an overload, on both hosts..." >&2
repl_overload_in="$scratch/repl-overload-in.txt"
cat > "$repl_overload_in" <<'REPL'
f(x: int) -> string => "int"
f(s: string) -> string => "string"
f(1)
f("a")
f(x: int) -> string => "int 2"
f(1)
f("b")
sqrt(x: double) -> double => 99.0
sqrt(4.0)
REPL
# An earlier cell's function stays callable beside a later cell's that
# takes other arguments; of two taking the same arguments the later is
# called; and a cell's function shadows a library one.
cat > "$scratch/repl-overload-expected.txt" <<'REPL'
ghūl repl; :help for commands
> > > string: int
> string: string
> > string: int 2
> string: string
> > double: 99
>
REPL
for target in dotnet native; do
    dotnet "$cli" repl --target "$target" < "$repl_overload_in" > "$scratch/repl-overload.out" 2> "$scratch/repl-overload.err" || {
        echo "smoke: ghul repl --target $target exited non-zero:" >&2
        cat "$scratch/repl-overload.out" "$scratch/repl-overload.err" >&2
        exit 1
    }
    if ! diff <(sed 's/ *$//' "$scratch/repl-overload.out" | sed '/^$/d') "$scratch/repl-overload-expected.txt" >&2; then
        echo "smoke: ghul repl --target $target did not keep an earlier cell's overload (< shown, > expected)" >&2
        cat "$scratch/repl-overload.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl' keeps going after cells whose compiled form holds generated names..." >&2
repl_generated_in="$scratch/repl-generated-in.txt"
cat > "$repl_generated_in" <<'REPL'
let up = ["ann"] |> map(n => n.to_upper()) |> collect_mutable()

count_async() -> Concurrency.Future[int] is
    await Concurrency.Future.delay(1)
    return 7
si

struct V(x: int)

+(a: V, b: V) -> V => V(a.x + b.x)

union Tree is LEAF(value: int); NODE(left: Tree, right: Tree); si

total(t: Tree) -> int => case t when l: Tree.LEAF then l.value when n: Tree.NODE then total(n.left) + total(n.right) esac

"after {count_async().result} {(V(1) + V(2)).x} {total(Tree.NODE(Tree.LEAF(2), Tree.LEAF(3)))} {up[0]}"

:quit
REPL
repl_generated_out="$(dotnet "$cli" repl < "$repl_generated_in" 2>"$scratch/repl-generated.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl-generated.err" >&2
    exit 1
}
# A lambda, an async function, an operator and a union each compile to names
# no later cell may import; the last cell uses what each defined.
if [[ "$repl_generated_out" != *"after 7 3 5 ANN"* ]]; then
    echo "smoke: expected the repl to show 'after 7 3 5 ANN', got:" >&2
    echo "$repl_generated_out" >&2
    cat "$scratch/repl-generated.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl' adds to types declared in earlier cells with partial and impl..." >&2
repl_carry_in="$scratch/repl-carry-in.txt"
cat > "$repl_carry_in" <<'REPL'
class POINT(x: int, y: int) is
    _secret: int
    init(..) is _secret = 7 si
si

area(q: POINT) -> int => q.x * q.y

partial POINT is
    norm() -> int => x * x + y * y + _secret
si

struct V(a: int)

partial V is
    doubled() -> int => a * 2
si

union Chain[T] is END; LINK(head: T, tail: Chain[T]); si

trait Printer is print() -> string; si

impl Printer for Chain[T] is
    print() -> string => if let (head, tail): LINK = self then "{head} {tail.print()}" else "end" fi
si

"carried {POINT(3, 4).norm()} {V(4).doubled()} {Chain.LINK(1, Chain.END[int]).print()}"

:quit
REPL
repl_carry_out="$(dotnet "$cli" repl < "$repl_carry_in" 2>"$scratch/repl-carry.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl-carry.err" >&2
    exit 1
}
# A cell's diagnostics and notes go to standard error with its output.
repl_carry_all="$repl_carry_out$(cat "$scratch/repl-carry.err")"
for expected in "carried 32 8 1 end" "still using previous POINT: area"; do
    if [[ "$repl_carry_all" != *"$expected"* ]]; then
        echo "smoke: expected the repl to show '$expected', got:" >&2
        echo "$repl_carry_out" >&2
        cat "$scratch/repl-carry.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl --target native' adds to types declared in earlier cells, and names what still uses the earlier type..." >&2
repl_carry_out="$(dotnet "$cli" repl --target native < "$repl_carry_in" 2>"$scratch/repl-carry.err")" || {
    echo "smoke: ghul repl --target native exited non-zero:" >&2
    cat "$scratch/repl-carry.err" >&2
    exit 1
}
repl_carry_all="$repl_carry_out$(cat "$scratch/repl-carry.err")"
for expected in "carried 32 8 1 end" "still using previous POINT: area"; do
    if [[ "$repl_carry_all" != *"$expected"* ]]; then
        echo "smoke: expected ghul repl --target native to show '$expected', got:" >&2
        echo "$repl_carry_out" >&2
        cat "$scratch/repl-carry.err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl' lets a later cell use an earlier cell's underscore names..." >&2
repl_private_in="$scratch/repl-private-in.txt"
cat > "$repl_private_in" <<'REPL'
_helper(n: int) -> int => n + 1

class _HIDDEN(value: int)

class Q(v: int) is
    bump() -> int => _helper(v)
si

partial Q is
    twice() -> int => _helper(v) * 2
si

"private {_helper(1)} {_HIDDEN(42).value} {Q(3).twice()}"

:quit
REPL
repl_private_out="$(dotnet "$cli" repl < "$repl_private_in" 2>"$scratch/repl-private.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl-private.err" >&2
    exit 1
}
if [[ "$repl_private_out" != *"private 2 42 8"* ]]; then
    echo "smoke: expected the repl to show 'private 2 42 8', got:" >&2
    echo "$repl_private_out" >&2
    cat "$scratch/repl-private.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl' extends a class declared in an earlier submission..." >&2
repl_extend_in="$scratch/repl-extend-in.txt"
cat > "$repl_extend_in" <<'REPL'
class SHAPE is
    init() is si
    name() -> string => "shape"
si

class CIRCLE: SHAPE is
    init() is super.init() si
    name() -> string => "circle"
si

CIRCLE().name()

:quit
REPL
repl_extend_out="$(dotnet "$cli" repl < "$repl_extend_in" 2>"$scratch/repl-extend.err")" || {
    echo "smoke: ghul repl exited non-zero:" >&2
    cat "$scratch/repl-extend.err" >&2
    exit 1
}
if [[ "$repl_extend_out" != *"circle"* ]]; then
    echo "smoke: expected a subclass of an earlier submission's class to work, got:" >&2
    echo "$repl_extend_out" >&2
    cat "$scratch/repl-extend.err" >&2
    exit 1
fi

echo "smoke: a redefinition reads the value it replaces..." >&2
repl_redefine_in="$scratch/repl-redefine-in.txt"
cat > "$repl_redefine_in" <<'REPL'
let x = 10, y = 20
let x = x + y
x
:quit
REPL
repl_redefine_out="$(dotnet "$cli" repl < "$repl_redefine_in" 2>"$scratch/repl-redefine.err")" || true
if [[ "$repl_redefine_out" != *"30"* ]]; then
    echo "smoke: expected 'let x = x + y' to read the earlier x, got:" >&2
    echo "$repl_redefine_out" >&2
    cat "$scratch/repl-redefine.err" >&2
    exit 1
fi

echo "smoke: a line holding only . ends a cell and is not compiled..." >&2
repl_dot_in="$scratch/repl-dot-in.txt"
cat > "$repl_dot_in" <<'REPL'
.
41
.
let unfinished = (1 +
.
"after the dot"
:quit
REPL
repl_dot_out="$(dotnet "$cli" repl < "$repl_dot_in" 2>"$scratch/repl-dot.err")" || true
for expected in "41" "after the dot"; do
    if [[ "$repl_dot_out" != *"$expected"* ]]; then
        echo "smoke: expected the repl to show '$expected' around a . line, got:" >&2
        echo "$repl_dot_out" >&2
        cat "$scratch/repl-dot.err" >&2
        exit 1
    fi
done
if ! grep -q "^cell-2: " "$scratch/repl-dot.err"; then
    echo "smoke: expected the . line to end the unfinished cell and report it, stderr was:" >&2
    cat "$scratch/repl-dot.err" >&2
    exit 1
fi

echo "smoke: a cell that does not compile leaves the session unchanged..." >&2
repl_bad_in="$scratch/repl-bad-in.txt"
cat > "$repl_bad_in" <<'REPL'
let y = 1

let z = no_such_name

use IO.Std.write_line
write_line("{y}")

:quit
REPL
repl_bad_out="$(dotnet "$cli" repl < "$repl_bad_in" 2>"$scratch/repl-bad.err")" || true
if [[ "$repl_bad_out" != *"1"* ]]; then
    echo "smoke: expected the repl to still know y after a failed cell, got:" >&2
    echo "$repl_bad_out" >&2
    exit 1
fi
if ! grep -q "no_such_name" "$scratch/repl-bad.err"; then
    echo "smoke: expected the failed cell to be reported, stderr was:" >&2
    cat "$scratch/repl-bad.err" >&2
    exit 1
fi
if ! grep -q "^cell-[0-9]*: " "$scratch/repl-bad.err" || grep -q "/tmp" "$scratch/repl-bad.err"; then
    echo "smoke: expected the failed cell to be named by its label, not its file, stderr was:" >&2
    cat "$scratch/repl-bad.err" >&2
    exit 1
fi
dotnet "$cli" repl --no-server < "$repl_bad_in" > /dev/null 2> "$scratch/repl-bad-spawn.err" || true
if ! grep -q "^cell-[0-9]*: " "$scratch/repl-bad-spawn.err" || grep -q "/tmp" "$scratch/repl-bad-spawn.err"; then
    echo "smoke: expected --no-server to name the failed cell by its label too, stderr was:" >&2
    cat "$scratch/repl-bad-spawn.err" >&2
    exit 1
fi

# The compile server is the default, so every session above went through
# it; none of them should have had to fall back.
for err in "$scratch/repl.err" "$scratch/repl-values.err" "$scratch/repl-extend.err" "$scratch/repl-bad.err"; do
    if grep -q "compiling per cell" "$err"; then
        echo "smoke: a session fell back from the compile server:" >&2
        cat "$err" >&2
        exit 1
    fi
done

echo "smoke: 'ghul repl --no-server' starts the compiler for each cell..." >&2
repl_spawn_out="$(dotnet "$cli" repl --no-server < "$repl_in" 2>"$scratch/repl-spawn.err")" || {
    echo "smoke: ghul repl --no-server exited non-zero:" >&2
    cat "$scratch/repl-spawn.err" >&2
    exit 1
}
if [[ "$repl_spawn_out" != *"now a string 101 7 2"* ]]; then
    echo "smoke: expected the spawn backend to give the same answers, got:" >&2
    echo "$repl_spawn_out" >&2
    cat "$scratch/repl-spawn.err" >&2
    exit 1
fi

echo "smoke: an import typed on its own line stays in force..." >&2
repl_use_in="$scratch/repl-use-in.txt"
cat > "$repl_use_in" <<'REPL'
use IO.Path.combine
combine("a", "b")
:quit
REPL
repl_use_out="$(dotnet "$cli" repl < "$repl_use_in" 2>"$scratch/repl-use.err")" || true
if [[ "$repl_use_out" != *"a/b"* ]]; then
    echo "smoke: expected an import from one cell to reach the next, got:" >&2
    echo "$repl_use_out" >&2
    cat "$scratch/repl-use.err" >&2
    exit 1
fi

echo "smoke: 'ghul repl --no-default-use' leaves the default imports out..." >&2
repl_bare_in="$scratch/repl-bare-in.txt"
cat > "$repl_bare_in" <<'REPL'
write_line("unimported")
use IO.Std.write_line
write_line("imported")
:quit
REPL
repl_bare_out="$(dotnet "$cli" repl --no-default-use < "$repl_bare_in" 2>"$scratch/repl-bare.err")" || true
if [[ "$repl_bare_out" == *"unimported"* || "$repl_bare_out" != *"imported"* ]]; then
    echo "smoke: expected write_line only once it was imported, got:" >&2
    echo "$repl_bare_out" >&2
    cat "$scratch/repl-bare.err" >&2
    exit 1
fi

echo "smoke: ':reset' forgets what earlier cells defined..." >&2
repl_reset_in="$scratch/repl-reset-in.txt"
cat > "$repl_reset_in" <<'REPL'
let secret = 5
:reset
let after = 6
secret
after
:quit
REPL
repl_reset_out="$(dotnet "$cli" repl < "$repl_reset_in" 2>"$scratch/repl-reset.err")" || true
if [[ "$repl_reset_out" != *"6"* || "$repl_reset_out" == *"5"* ]]; then
    echo "smoke: expected only the cell after the reset to be known, got:" >&2
    echo "$repl_reset_out" >&2
    exit 1
fi
if ! grep -q "secret" "$scratch/repl-reset.err"; then
    echo "smoke: expected the name from before the reset to be reported unknown, stderr was:" >&2
    cat "$scratch/repl-reset.err" >&2
    exit 1
fi

echo "smoke: ':complete' and ':hover' see an earlier cell's names..." >&2
repl_analysis_in="$scratch/repl-analysis-in.txt"
cat > "$repl_analysis_in" <<'REPL'
let answer = 41
:complete ans
:hover answer
:quit
REPL
repl_analysis_out="$(dotnet "$cli" repl < "$repl_analysis_in" 2>"$scratch/repl-analysis.err")" || true
for expected in "answer" "answer: int"; do
    if [[ "$repl_analysis_out" != *"$expected"* ]]; then
        echo "smoke: expected completion and hover to show '$expected', got:" >&2
        echo "$repl_analysis_out" >&2
        cat "$scratch/repl-analysis.err" >&2
        exit 1
    fi
done

compile_servers() {
    pgrep -af -- "--compile-server|--analyse" | grep -F "$HOME/" || true
}

if [[ -n "$(compile_servers)" ]]; then
    echo "smoke: a compile server outlived its session:" >&2
    compile_servers >&2
    exit 1
fi

echo "smoke: 'ghul repl --protocol' answers each request with one JSON line..." >&2
cat > "$scratch/protocol-in.txt" <<'PROTOCOL'
{"id": 1, "op": "evaluate", "source": "write_line(\"hi\")\n6 * 7"}
{"id": 2, "op": "evaluate", "source": "let n: int = \"x\""}
{"id": 3, "op": "close"}
PROTOCOL
cat > "$scratch/protocol-expected.txt" <<'PROTOCOL'
{"id":1,"cell":1,"status":"ok","type":"int","text":"42","output":"hi\n","error_output":"","diagnostics":[]}
{"id":2,"cell":2,"status":"failed","output":"","error_output":"","diagnostics":[{"severity":"error","code":"cannot-convert-type","message":"\u0027string\u0027 is not assignable to \u0027int\u0027","line":1,"column":5,"end_line":1,"end_column":17,"related":[]}]}
{"id":3,"status":"closed"}
PROTOCOL
for target in dotnet native; do
    timeout 300 dotnet "$cli" repl --target "$target" --protocol < "$scratch/protocol-in.txt" > "$scratch/protocol.out" 2> "$scratch/protocol.err" || {
        echo "smoke: ghul repl --target $target --protocol exited non-zero:" >&2
        cat "$scratch/protocol.out" "$scratch/protocol.err" >&2
        exit 1
    }
    if ! diff "$scratch/protocol.out" "$scratch/protocol-expected.txt" >&2; then
        echo "smoke: ghul repl --target $target --protocol replied with something else (< replied, > expected)" >&2
        cat "$scratch/protocol.err" >&2
        exit 1
    fi
done

# A compiler with the session capability counted-value writes a native
# cell's value with its length, so a value can span lines and a thread still
# printing can't run into it. Older compilers write it as one line, and these
# checks wait for one that has it.
compiler_version="$(dotnet "$cli" version | sed -n 's/^ghul\.compiler //p')"
if "$repo_root/tests/compiler-has.sh" "$compiler_version" counted-value; then
    echo "smoke: a native value whose text spans lines is read whole..." >&2
    cat > "$repl_native_in" <<'REPL'
"two\nlines"
[1, 2; 3, 4]
class Card(name: string) is to_string() -> string => "card\n  {name}"; si
Card("ace")
REPL
    cat > "$scratch/repl-native-expected.txt" <<'REPL'
ghūl repl; :help for commands
> string: two
lines
> ARRAY_2[int]: [[1, 2], [3, 4]]
> > Card: card
  ace
>
REPL
    dotnet "$cli" repl --target native < "$repl_native_in" > "$scratch/repl-native.out" 2> "$scratch/repl-native.err" || {
        echo "smoke: ghul repl --target native exited non-zero:" >&2
        cat "$scratch/repl-native.out" "$scratch/repl-native.err" >&2
        exit 1
    }
    if ! diff <(sed 's/ *$//' "$scratch/repl-native.out") "$scratch/repl-native-expected.txt" >&2; then
        echo "smoke: ghul repl --target native showed a multi-line value some other way (< shown, > expected)" >&2
        cat "$scratch/repl-native.err" >&2
        exit 1
    fi

    cat > "$scratch/protocol-in.txt" <<'PROTOCOL'
{"id": 1, "op": "evaluate", "source": "IO.Std.write(\"x\")\n\"two\\nlines\""}
{"id": 2, "op": "evaluate", "source": "[1, 2; 3, 4]"}
{"id": 3, "op": "evaluate", "source": "class Card(name: string) is to_string() -> string => \"card\\n  {name}\"; si\nCard(\"ace\")"}
{"id": 4, "op": "close"}
PROTOCOL
    cat > "$scratch/protocol-expected.txt" <<'PROTOCOL'
{"id":1,"cell":1,"status":"ok","type":"string","text":"two\nlines","output":"x","error_output":"","diagnostics":[]}
{"id":2,"cell":2,"status":"ok","type":"ARRAY_2[int]","text":"[[1, 2], [3, 4]]","output":"","error_output":"","diagnostics":[]}
{"id":3,"cell":3,"status":"ok","type":"Card","text":"card\n  ace","output":"","error_output":"","diagnostics":[]}
{"id":4,"status":"closed"}
PROTOCOL
    for target in dotnet native; do
        timeout 300 dotnet "$cli" repl --target "$target" --protocol < "$scratch/protocol-in.txt" > "$scratch/protocol.out" 2> "$scratch/protocol.err" || {
            echo "smoke: ghul repl --target $target --protocol exited non-zero:" >&2
            cat "$scratch/protocol.out" "$scratch/protocol.err" >&2
            exit 1
        }
        if ! diff "$scratch/protocol.out" "$scratch/protocol-expected.txt" >&2; then
            echo "smoke: ghul repl --target $target --protocol replied to multi-line values with something else (< replied, > expected)" >&2
            cat "$scratch/protocol.err" >&2
            exit 1
        fi
    done

    # The thread is still printing when the cell's value is written: every
    # "t" belongs to an output, and none to the value.
    echo "smoke: a native thread still printing doesn't run into the cell's value..." >&2
    cat > "$scratch/protocol-in.txt" <<'PROTOCOL'
{"id": 1, "op": "evaluate", "source": "let t = Concurrency.start(() -> int => (for i in 0..2000 do IO.Std.write(\"t\") od; 0))\n\"v\""}
{"id": 2, "op": "evaluate", "source": "t.join()"}
{"id": 3, "op": "close"}
PROTOCOL
    timeout 300 dotnet "$cli" repl --target native --protocol < "$scratch/protocol-in.txt" > "$scratch/protocol.out" 2> "$scratch/protocol.err" || {
        echo "smoke: ghul repl --target native --protocol exited non-zero:" >&2
        cat "$scratch/protocol.out" "$scratch/protocol.err" >&2
        exit 1
    }
    printed="$(grep -o '"output":"t*"' "$scratch/protocol.out" | sed 's/^"output":"//' | tr -cd t | wc -c)"
    if ! grep -q '^{"id":1,"cell":1,"status":"ok","type":"string","text":"v",' "$scratch/protocol.out" || [ "$printed" -ne 2000 ]; then
        echo "smoke: a thread's output ran into a cell's value, or went missing ($printed of 2000 printed):" >&2
        cat "$scratch/protocol.out" "$scratch/protocol.err" >&2
        exit 1
    fi
else
    echo "smoke: compiler $compiler_version doesn't have counted-value; skipping the multi-line value checks" >&2
fi

echo "smoke: a signal ends the session and its compile server..." >&2
repl_fifo="$scratch/repl-fifo"
mkfifo "$repl_fifo"
dotnet "$cli" repl < "$repl_fifo" > /dev/null 2>&1 &
repl_pid=$!
exec 3> "$repl_fifo"
for _ in $(seq 60); do
    [[ -n "$(compile_servers)" ]] && break
    sleep 0.5
done
if [[ -z "$(compile_servers)" ]]; then
    echo "smoke: the session never started its compile server" >&2
    exit 1
fi
kill -TERM "$repl_pid"
wait "$repl_pid" || true
exec 3>&-
for _ in $(seq 20); do
    [[ -z "$(compile_servers)" ]] && break
    sleep 0.25
done
if [[ -n "$(compile_servers)" ]]; then
    echo "smoke: a compile server outlived a session ended by a signal:" >&2
    compile_servers >&2
    exit 1
fi

echo "smoke: 'ghul add' writes the newest release and moves the pin when run again..." >&2
add_repo="$scratch/add-lib"
git init -q "$add_repo"
git -C "$add_repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
git -C "$add_repo" tag v1.2.3
add_project="$scratch/add-project"
dotnet "$cli" new "$add_project" > /dev/null 2>&1
(
    cd "$add_project"
    dotnet "$cli" add lib "file://$add_repo" > "$scratch/add.out" 2>&1 || { cat "$scratch/add.out" >&2; exit 1; }
    grep -q '"lib": { "git": "file://'"$add_repo"'", "version": "\^1.2.3" }' ghul-project.json || {
        echo "smoke: 'ghul add' did not write the newest release:" >&2
        cat ghul-project.json >&2
        exit 1
    }
    git -C "$add_repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
    git -C "$add_repo" tag v1.3.0
    dotnet "$cli" add lib "file://$add_repo" > "$scratch/add.out" 2>&1 || { cat "$scratch/add.out" >&2; exit 1; }
    grep -q '"version": "\^1.3.0"' ghul-project.json || {
        echo "smoke: adding again did not move the pin to 1.3.0:" >&2
        cat ghul-project.json >&2
        exit 1
    }
    [[ "$(grep -c '"lib"' ghul-project.json)" -eq 1 ]] || {
        echo "smoke: adding again wrote a second entry:" >&2
        cat ghul-project.json >&2
        exit 1
    }
)

echo "smoke: 'ghul add' takes a ghul-lang library by name, and asks for the URL of any other..." >&2
(
    cd "$add_project"
    GHUL_RUNTIME_REPOSITORY="file://$add_repo" dotnet "$cli" add ghul-runtime > "$scratch/add.out" 2>&1 || { cat "$scratch/add.out" >&2; exit 1; }
    grep -q '"ghul-runtime": { "git": "file://'"$add_repo"'", "version": "\^1.3.0" }' ghul-project.json || {
        echo "smoke: 'ghul add ghul-runtime' did not use the runtime's repository:" >&2
        cat ghul-project.json >&2
        exit 1
    }
    if dotnet "$cli" add unknown-lib > "$scratch/add.out" 2>&1; then
        echo "smoke: 'ghul add' took a name it does not know without a URL" >&2
        exit 1
    fi
    grep -q "unknown-lib: unknown library" "$scratch/add.out" || { cat "$scratch/add.out" >&2; exit 1; }
)

echo "smoke: all checks passed" >&2
