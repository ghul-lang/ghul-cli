# ghūl CLI

[![CI](https://img.shields.io/github/actions/workflow/status/ghul-lang/ghul-cli/ci.yml?branch=main)](https://github.com/ghul-lang/ghul-cli/actions/workflows/ci.yml?query=branch%3Amain)
[![NuGet version (ghul.cli)](https://img.shields.io/nuget/v/ghul.cli.svg)](https://www.nuget.org/packages/ghul.cli/)
[![License](https://img.shields.io/github/license/ghul-lang/ghul-cli)](https://github.com/ghul-lang/ghul-cli/blob/main/LICENSE)
[![ghūl](https://img.shields.io/badge/gh%C5%ABl-100%25!-information)](https://ghul.dev)

`ghul` is the command-line tool for [ghūl](https://ghul.dev). It:

- runs a script directly, with no project file, and on Linux as a `#!` command
- builds, runs and tests projects as native executables, WebAssembly or .NET programs
- installs the compiler and the tools a build needs (`ghul install`)
- runs an interactive session (`ghul repl`)
- tells an editor which compiler and options a project builds with
- fetches a Rosetta Code solution as a project (`ghul rosetta`)

`ghul` runs a ghūl script directly, with no project file.
On Linux a script can start with a `#!` line and run as a command.

```ghul
#!/usr/bin/env ghul

entry(args: string[]) is
    write_line("hello, {if args.count > 0 then args[0] else "world" fi}")
si
```

```sh
chmod +x greet.ghul
./greet.ghul world
# hello, world
```

Without the `#!` line, name the script:

```sh
ghul greet.ghul world
```

A script that declares no namespace gets the compiler's default imports
(`use default`), so it can use `write_line`, the pipes and the collections
with no `use`. This needs `ghul.compiler` 60.2.0 or newer. With an older
compiler, a script writes its own `use` lines.

## installing

There are two ways to install `ghul`, and which to use depends on whether the
machine has .NET.

### as a .NET tool

```sh
dotnet tool install -g ghul.cli
```

This is the complete tool: scripts, `#!` scripts, projects for both targets,
the REPL and the Jupyter kernel. `dotnet tool` comes with the .NET 10 SDK;
once installed, `ghul` runs on the .NET runtime alone.

The first time it runs, `ghul` downloads its own copy of `ghul.compiler` into
`~/.cache/ghul-cli/compilers/dotnet` (under `$XDG_CACHE_HOME/ghul-cli` where that
is set), straight from the NuGet feed. Each way of running the compiler has a
directory of its own under `compilers`, named as `--compiler-host` names it:
`dotnet`, `native` and `wasm`, with `llvm` for the compiler built for llvm.
There is nothing else to set up.
Several compiler versions can be installed at once; where none is named, the
highest installed is the one used.

`dotnet tool update -g ghul.cli` updates it.

### without .NET

On Linux and macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/ghul-lang/ghul-cli/main/install.sh | sh
```

On Windows, in PowerShell:

```powershell
irm https://raw.githubusercontent.com/ghul-lang/ghul-cli/main/install.ps1 | iex
```

This installs `ghul` as a native executable, built with .NET Native AOT, which
needs no .NET runtime and no SDK. It is built for Linux on x64 and on arm64, a
Raspberry Pi 4 or 5 among them, for macOS on Apple silicon, and for Windows on
x64 and on arm64. The
archive holds the tool alone, so the compiler is never out of date with it:
the first build fetches one into the compiler cache above: the compiler
built for llvm by default on Linux, and the wasm-built compiler under Node
elsewhere. On Linux and macOS the tool goes into `~/.local/opt/ghul`, linked
from `~/.local/bin/ghul`; on Windows it goes into `%LOCALAPPDATA%\ghul`, which
is added to the user's `PATH`. `sh install.sh --help` and `install.ps1 --help`
list the options, and `--dry-run` reports what either would do. Each finds the
latest release through the GitHub API, and where the API refuses, as it can for
an address that has made too many requests, through the release page instead.

`ghul update` updates it in place.

Without .NET, `ghul` builds projects for the llvm and wasm targets. An llvm
build links a native executable with `ghul-llvm`, which `ghul` fetches the
first time it is needed. A wasm build runs with Node.js 22.19 or later on the
22 line, 24.15 or later on the 24 line, or 25 or later; where the machine has
none, `ghul` says so and that `ghul install node` brings one in, and on Linux
x64 that the llvm target builds a native executable without it. Both fetch
ghul-runtime with `git`.

Without .NET, the compiler itself is the one built for llvm, a native
executable, on Linux x64 and arm64, fetched the first time it is needed; it
needs no Node to run. Elsewhere it is the wasm-built one, run by Node: a
single archive every release publishes for every platform. The Node it runs
under is the one on `PATH`, or the one `ghul install node` brought in.

Which machines that covers follows from the builds that exist. A machine with
no .NET at all is one the native archive is built for: Linux on x64 or arm64,
macOS on Apple silicon, or Windows on x64 or arm64. `ghul` builds for wasm, for llvm on Linux x64 and
arm64, and for dotnet where .NET is installed (see "builds for .NET").

A script, `ghul script.ghul`, a `#!/usr/bin/env ghul` script or one read from
standard input, builds for llvm on Linux x64 and arm64, fetching ghul-llvm the
first time as a project does, and for wasm elsewhere; `GHUL_TARGET` names
another target. Where ghul-llvm is released for the platform but cannot be
fetched, the script runs on wasm and `ghul` says why on standard error. A
script is cached, by the script, the target, the compiler and the libraries
and `ghul-llvm` it was built with, so it compiles once. A script that
compiles says nothing.

The REPL works without .NET on Linux x64 and arm64. With no .NET to host the
cells, `ghul repl` starts the native session, as `ghul repl --target llvm`
does: each cell is compiled natively and run in a host process that keeps every
earlier cell loaded, in about one to two seconds a cell. It needs `ghul-llvm`,
which `ghul` fetches the first time. Ctrl-C ends a running cell and keeps the
session, and completion and hover work.

What does not work without .NET, today: **the Jupyter kernel.** Each cell is
compiled to a .NET assembly and run inside the tool, which the native build
cannot do.

A wasm program can use only what the wasm target supports, which is much less
than .NET:

- the core library is a small subset of the .NET base class library, so most
  `System.*` APIs do not exist there, and a program naming one is told the
  name is not found
- files live in memory: a program can read only what it has written itself,
  and what it writes is also written beneath the working directory
- asynchronous functions, `await` and `decimal` are not supported yet

[ghul.dev/webassembly.html](https://ghul.dev/webassembly.html) lists what the
wasm target supports, and is kept current as the gaps close.

## commands

```sh
ghul [--no-cache] [--] <script> [args...]   # run a script (see below)
ghul run [--no-cache] <script> [args...]    # run any file as a script
ghul compile [--no-cache] <script.ghul>     # compile, and print the path to the result
ghul new <name> [--target <names>]           # create a project to build and run
ghul add <name> [<git-url>]                  # depend on the newest release of a library (writes ^newest)
ghul rosetta <task>[/<part>] [<directory>]  # fetch a Rosetta Code solution as a project
ghul build [--target <name>] [--debug] [--optimise <0-3>] [--emit <asm|ll>] [overrides]  # build the project in this directory
ghul run [--target <name>] [--debug] [--optimise <0-3>] [overrides] [-- args...]  # build, then run it
ghul test [--target <name>] [--debug] [--optimise <0-3>] [--capture] [overrides] [-- runner args...]  # build the project with its tests, then run them
ghul project response-file|compiler|show    # what editors read; show prints the manifest a build reads
ghul install <compiler|wasmtime|node|llvm>  # install or update a component
ghul update [--check]                     # update ghul and every installed tool to the newest release
ghul cache clear                            # empty the compiled-script cache
ghul repl [--no-server] [--no-default-use]  # start an interactive session
ghul version                                # print the versions of ghul and ghul.compiler
ghul --help, or -h after ghul or any command  # print the usage
```

With no command, `ghul` runs a file only if it looks like a script. A script
is a file whose name ends in `.ghul`, or an executable file that starts with
`#!`. `ghul` refuses any other file and names `ghul run` as the way to run it.

`ghul run` runs the file it is given, whatever the file looks like. A
`#!/usr/bin/env ghul` line runs the script this way.

To run a script named `run`, `new`, `compile`, `cache`, `install-compiler`,
`update` or `version`, write `ghul -- <name>`.

`ghul compile` builds the script exactly as running it would, into the same
cache entry, and prints the path to what runs: for wasm the loader, which
`node` runs, and for llvm the executable. It installs the compiler first if
it needs to, and it does not run the result. The path is the only thing it
writes to standard output, so `$(ghul compile script.ghul)` runs an llvm
build and `node $(GHUL_TARGET=wasm ghul compile script.ghul)` a wasm one.
Compiler messages go to standard error.

`ghul install compiler` installs `ghul.compiler` into `ghul`'s own compiler
store, so that the first script does not wait for the install. It installs the
compiler this machine uses: the compiler built for llvm on Linux for x64 and
arm64, and the wasm-built compiler, run by Node.js, everywhere else, with a
Node.js fetched first where there is none. The managed compiler is installed
only where it is named, by `--compiler-host dotnet` or by
the configuration file's `defaults.compiler-host` (see "compiler hosts"
below), which names the one to use instead of the built-in choice. A store
that already holds a managed or a Native AOT compiler is kept up to date while
it is there. `install compiler` installs the latest release, and nothing if it is
already installed. A version cannot be chosen: the compiler, ghul-llvm,
Node.js, wasmtime and the compiler's library ghul-runtime are tools, and
always the newest release. What a project depends on is pinned in its
manifest's `dependencies`. `GHUL_COMPILER_FEED` names a different feed to download from, for a
mirror or an offline network.

`ghul install llvm` installs the ghul-llvm tool the llvm target links with. It
needs no compiler: it takes the newest release. It
is released for Linux on x64 and arm64. `ghul install wasmtime`
installs the wasmtime host that runs wasm programs where there is no Node.js;
a run that needs it and finds it missing downloads the latest release first.
`ghul install node` brings a Node.js distribution into the cache from
nodejs.org — the newest LTS release that runs the wasm target, falling back
to the newest release when no LTS does, verified against the release's
published checksums — for a machine that wants the node host
without installing Node system-wide.

`ghul install compiler --llvm` installs the compiler built with the llvm
target instead, a native executable that builds for the `wasm` and `llvm`
targets only, into a store of its own, as `defaults.compiler-host` set to
`llvm` does. It is published for Linux on x64 and arm64.

`ghul install-compiler` and `ghul install-compiler --llvm` still work, with a
note pointing at the new spellings: `ghul install compiler` and `ghul install
compiler --llvm`.

`ghul update` updates a `ghul` installed without .NET to the latest release. It runs that release's
own install script, after checking it against the published sha256, so the
tool is replaced the same way a fresh install puts it in place. A `ghul`
installed as a .NET tool is updated by `dotnet tool update -g ghul.cli`
instead, which `ghul update` prints. It then brings every component that is
installed up to date: each compiler, ghul-llvm, Node.js and the wasmtime host.
A component that is not installed is left alone and not mentioned, and what
is said is what is being done or what went wrong. `--check` reports what has
a newer release and changes nothing. A release can come without the arm64
archive, where its arm64 build did not succeed: there `ghul update` says so and
keeps the installed `ghul`, and `install.sh` installs the newest release that
has one. `GHUL_CLI_API` and `GHUL_CLI_RELEASES` name a mirror, as they do for
`install.sh`, and `GHUL_CLI_RELEASES_INDEX` names the list of recent releases
`install.sh` looks through. `GHUL_CLI_LATEST` names the page that redirects to
the latest release, read where the API refuses. Everything `ghul` says about
its own work begins `ghul: `.

A `-` in place of the script reads the source from standard input. This
works for running and for compiling:

```sh
echo 'entry() is IO.Std.write_line("hi") si' | ghul -
curl -fsSL https://example.com/greet.ghul | ghul -
```

`--no-cache` compiles the script again even if the cache already holds a
result for it. Write it before the script, or before `run` or `compile`. Use
it when a cached result looks wrong. `ghul cache clear` empties the whole
cache.

## projects

A directory holding a `ghul-project.json` is a project. The manifest names
the project, says whether it is a program or a library, which targets it
builds for and where its sources are.

`ghul new` creates a project, then `ghul run` builds and runs it:

```sh
ghul new hello
cd hello
ghul run      # on Linux, builds into out/llvm/ and runs the executable
```

`ghul new`'s `--target` takes `wasm` or `llvm`, or both separated by a comma.
On Linux x64 and arm64, where ghul-llvm is released, it defaults to
`llvm,wasm`: a build is native, and `ghul run --target wasm` builds the same
project for WebAssembly and runs it under Node.js. Elsewhere it defaults to
`wasm,llvm`, and a build is for wasm. An existing manifest keeps the order it
lists.
The new directory holds the manifest, `ghul-project.json`; `src/main.ghul`,
whose entry writes `hello`; and a `.gitignore` for `out/`. A directory that
already exists and is not empty is refused. The program is:

```ghul
use IO.Std.write_line

entry() is
    write_line("hello")
si
```

The first build installs the compiler and fetches the libraries; later builds
reuse them. A project's sources get no implicit imports, so they `use` what
they call, or start with `use default` for `write_line`, the pipes and the
collections.

[Projects](https://github.com/ghul-lang/ghul-cli/blob/main/docs/projects.md) describes the manifest, libraries, tests, workspaces and collections, and `ghul rosetta`, which fetches a Rosetta Code solution as a project.

## targets and engines

A wasm program needs an engine to run the module: wasmtime, or Node.js
through the loader the compiler writes. (The host is the machine `ghul` runs
on.) Which engine is chosen in three steps, each filling only what the one
before leaves unset.

[Engines and global defaults](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md) describes how the engine and the compiler host are chosen, the global configuration, native executables and builds for .NET.

## tools for editors

Two commands exist for editors and other tools that analyze a project the
way its build compiles it, rather than for building it.

[Tools for editors](https://github.com/ghul-lang/ghul-cli/blob/main/docs/editor-tools.md) describes them.

## the REPL

`ghul repl` starts an interactive session. You type a cell, the session
compiles and runs it, and everything the cell defines stays available to the
cells after it:

```plaintext
1> let names mut = LIST[string]()
 | names.add("first")
2> for name in ["second", "third"] do
 |     names.add(name)
 | od
 | names
["first", "second", "third"]
```

[The REPL](https://github.com/ghul-lang/ghul-cli/blob/main/docs/repl.md) describes submitting cells, values, editing, history, completion and the session's commands.

## how it works

`ghul` compiles a script once for each combination of script content and
compiler version, and caches the result under `~/.cache/ghul-cli/scripts`.
The next run of an unchanged script runs the cached build.

`ghul` passes everything after the script path to the script as its
command-line arguments. The exit code of the script becomes the exit code of
`ghul`.

`ghul` takes a file lock while it installs the compiler, and another while it
compiles a script. When several scripts start at once, one process does each
piece of work and the others wait for it, so no process reads a half-written
result.

`ghul` has no options for reference assemblies. A script can use whatever
`ghul.compiler` finds by itself.

[CONTRIBUTING.md](https://github.com/ghul-lang/ghul-cli/blob/main/CONTRIBUTING.md) says how to build and test ghul-cli from source.
