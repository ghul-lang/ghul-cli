# engines and global defaults

A wasm program needs an engine to run the module: wasmtime, or Node.js
through the loader the compiler writes. (The host is the machine `ghul` runs
on.) Which engine is chosen in three steps, each filling only what the one
before leaves unset.

1. The project manifest's wasm section names it: `"wasm": { "engine":
   "wasmtime" }` or `"wasm": { "engine": "node" }`.
2. The machine's global configuration file,
   `~/.config/ghul/config.json`, names a default for every project that
   does not choose:

   ```json
   { "defaults": { "engine": { "wasm": "wasmtime" } } }
   ```

3. Nothing said anywhere, the built-in default is node, which runs these
   builds faster than the wasmtime host; where the machine has no node that
   runs the wasm target, a run says so and names `ghul install node`. The
   wasmtime host runs only where the manifest or the global file names it,
   and is fetched where it is missing. A host named by the manifest or the
   global file is honoured rather than swapped.

A project that names an engine itself is never overridden by the global file.
The file holds `defaults` alone, and `defaults` holds `engine` and
`compiler-host`; any other key is an error naming it. `defaults.prefer` and
`defaults.host` are refused: a project builds the first target it lists, and
the engine is `defaults.engine`.

When a run chooses the wasmtime host and finds it missing, it downloads the
newest release first, as the compiler is downloaded on first use.
`ghul install wasmtime` does the same ahead of time, and `ghul update`
refreshes ghul itself and every component already installed.

The compiler's messages go to standard error, and a failed build exits
with the compiler's status. The build uses the newest installed
`ghul.compiler`, which a manifest cannot pin: a manifest with a `compiler` is
refused.

`--debug` builds with debug information into `out/<target>-debug/`, beside
the ordinary build rather than over it, and `ghul run --debug` runs that build.
`--optimise <0-3>` sets the llvm target's optimisation level, which is
otherwise 2, or 0 for a debug build; a level other than that default adds
`-O<n>` to the directory, as in `out/llvm-O3/` or `out/llvm-debug-O2/`. The
manifest's llvm section may name a default level, `"llvm": { "optimise": 3 }`,
which the command line overrides. A chosen level needs ghul.compiler 65.16.0 or newer.

The `wasm` target writes
a WebAssembly module and the JavaScript loader the compiler puts beside it,
and runs under Node.js 22.19 or later on the 22 line, 24.15 or later on the 24
line, or 25 or later, which `ghul` checks before running it; Node 23 cannot
run it. A wasm build compiles in one library, ghul-runtime, fetched from Git
into `~/.cache/ghul-cli/libraries`. It carries two sets of sources: the core,
which gives the built-in types their members, and the runtime, which supplies
the pipes and the rest of `Ghul`. It is a library with releases of its own, so
a project declares it in its `dependencies`, which `ghul new` writes:

```json
"dependencies": {
    "ghul-runtime": { "version": ">=31.0.0" }
}
```

The repository is known, so a version alone is enough. It is a range as for
any dependency, and a build uses the newest release it admits: `>=` is a floor
and admits a newer major version, where `^` stops at the next one. `>=0.0.0`
says the project accepts any release. A `path` uses a checkout instead. A
project for wasm or llvm that leaves it out is refused, and the message names
the line to add with the newest release as the floor. The releases are
listed on every build; where GitHub cannot be reached, the release used last
is used again. A library that needs a newer compiler than the installed one
fails to compile with the compiler's own error, and `ghul update` brings the
compiler up to date.

A script is not a project and declares nothing: it is built with the newest
release of each.

Any other entry in `dependencies` names a source library a wasm build compiles
in after ghul-runtime: a directory holding a `ghul-project.json` that lists
`wasm` among its targets, declared by `path` or as a `git` repository at a
`version`, and fetched into the same cache. A `version` is a bare release
(exactly that one), `^1.2.3` (at least that, below the next major), `~1.2.3`
(at least that, below the next minor) or `>=1.2.3`, and resolves to the newest
matching release, listed on every build, with the one used last where GitHub
cannot be reached. A `branch` in place of the `version` reads the repository
at the head of that branch. As for a version, the head is looked up on every
build, so a branch that has moved is fetched again at its new commit, and the
commit it was at last is used where GitHub cannot be reached; each commit is
fetched once and kept. A `directory` with either names the library's directory
within the repository, so one repository can hold several libraries. A
library's own dependencies are
compiled in too, each before the libraries that use it, and a `path` in a
library's manifest is relative to that library.

A wasm build needs `ghul.compiler` 64.15.0 or newer. Where the newest
installed is older, the build installs the newest release and uses that.

Three options override the manifest for one build, which is how a repository
tests its own checkout and how a release is stamped. `--version <version>`
builds the program as that version in place of the manifest's `version`. `--compiler <command>` builds with the command given,
such as `dotnet /path/to/publish/ghul.dll`, in place of an installed compiler;
the libraries are the newest releases, as for any build. `--library <name>=<path>`, which can be given more than once,
compiles the source library `name` (such as `ghul-runtime`) from the
directory at `path`. All three work with `build`, `run` and `ghul project
response-file`, and `--compiler` with `ghul project compiler`.

Two environment variables override the manifest for every build, which is
how a test harness that drives `ghul` chooses the compiler for all of them.
`GHUL_COMPILER` is a compiler command, as `--compiler` takes one, which
overrides it. `GHUL_COMPILER_VERSION` is refused.

## compiler hosts

How the compiler is run is chosen by `--compiler-host` on `ghul project
compiler` and `ghul project response-file`, then by `defaults.compiler-host`
in the configuration file, for every build and every editor:

```json
{ "defaults": { "compiler-host": "llvm" } }
```

Named by neither, `ghul` chooses the same way on every machine, with .NET or
without: the compiler built for llvm where one is published, for Linux on x64
and arm64, with the wasm-built one as its fallback, and otherwise the
wasm-built one under Node. The managed compiler is used only where it is
named, and for a build for the dotnet target. A machine that used the managed
compiler before this choice changed fetches the compiler it now uses on its
next build, and says so.

- `wasm`: the wasm-built compiler, run by Node; `ghul` fetches a Node where
  there is none it can run.
- `dotnet`: the managed compiler, run by the .NET host.
- `native`: the Native AOT compiler, built for Linux x64 only.
- `llvm`: the compiler built for llvm, a native executable, for Linux on x64
  and arm64. It builds for wasm and llvm, and serves an editor's analysis.

Each is installed as it is needed into a directory of its own under the
compiler cache, `compilers/<host>`. Any other value, or a host this machine
cannot have, is an error naming the value. A compiler given as a command, by
`--compiler` or `GHUL_COMPILER`, runs as given whatever the host says. A
manifest does not choose the host. `GHUL_COMPILER_HOST` is ignored, with a
warning naming the option and the key that replaced it.

## native executables

A project that lists the `llvm` target builds a native executable for Linux
x86-64 into `out/llvm/`, and `ghul run --target llvm` runs it directly. With
ghul.compiler 65.8.0 or newer the executable needs an x86-64-v3 CPU (AVX2 and
BMI2, from about 2013 on). The
first such build also fetches the newest `ghul-llvm` release,
the linker and runtime it links with, into the same cache; setting `GHUL_LLVM`
to a `ghul-llvm` executable uses that one instead. The compiler's code
generation for this target is in its early stages, and a build reports what it
cannot yet compile.

A debug build for llvm carries DWARF line tables and variables, is
unoptimised unless `--optimise` says otherwise, and needs ghul.compiler
65.14.0 or newer. Where the manifest names no compiler and the newest installed
is older, the newest release is installed for it. `objdump` shows the source
beside the machine code, and `gdb` steps through it:

```sh
ghul build --debug
objdump -d -S out/llvm-debug/<name>
gdb out/llvm-debug/<name>
```

`ghul build --emit asm` writes the assembly the llvm target generates, for
reading rather than for assembling, and `--emit ll` writes the llvm IR
optimised at the build's level. Each goes into a directory of its own beside
the program's, named for the build's mode with `-asm` or `-ll` added:
`out/llvm-asm/<name>.s`, `out/llvm-O3-ll/<name>.ll`, `out/llvm-debug-asm/<name>.s`.
`--optimise` and `--debug` apply as they do to a program; at the default
level, 2, the listing is of the code `ghul build` would link. No program is
built, so `ghul run` and `ghul test` refuse `--emit`, and so does a build for
another target. The listing covers the whole module, the runtime library's
code included, not only the project's own functions.

```sh
ghul build --emit asm
less out/llvm-asm/<name>.s
```

## builds for .NET

A project that lists the `dotnet` target builds a .NET program into
`out/dotnet/<name>.exe`, and `ghul run --target dotnet` runs it with `dotnet`.
No .NET project file and no MSBuild are involved: the compiler is given the
.NET base library's reference assemblies, found as the compiler finds them
(the SDK's reference pack, or the runtime's own assemblies where only the
runtime is installed), and the `ghul-runtime` assembly. Only the compiler that
runs on .NET writes .NET assemblies, so a dotnet build always uses that one,
whatever compiler host is configured for the other targets.

The runtime stays an assembly on .NET rather than being compiled in. A
dotnet build references the `ghul.runtime` package at the release the
manifest's `ghul-runtime` dependency resolves to, taken from the NuGet
packages folder where a .NET build has restored it, or downloaded into
`~/.cache/ghul-cli/runtimes/<version>/` (`GHUL_RUNTIME_FEED` names another
feed); the compiler's own runtime serves where it is that release, and where
the dependency names a branch or a directory rather than a release. A program
has the assembly copied beside it, and the `.runtimeconfig.json` the compiler
writes. The other ghūl libraries the manifest names are compiled in from
source, as on the other targets, and each has to list `dotnet`. A library
builds to `out/dotnet/<name>.dll`.

A dotnet build references nothing else. A manifest asking for a NuGet
package, a project reference or a framework reference such as ASP.NET, under
`dotnet.packages`, `dotnet.frameworks` or a dependency naming a `nuget`
package, is refused: those programs are built with the .NET SDK from a
`.ghulproj` and `dotnet build`.

```sh
ghul new hello --target dotnet
cd hello && ghul run
```
