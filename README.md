# ghūl CLI

[![CI](https://img.shields.io/github/actions/workflow/status/ghul-lang/ghul-cli/ci.yml?branch=main)](https://github.com/ghul-lang/ghul-cli/actions/workflows/ci.yml?query=branch%3Amain)
[![NuGet version (ghul.cli)](https://img.shields.io/nuget/v/ghul.cli.svg)](https://www.nuget.org/packages/ghul.cli/)
[![License](https://img.shields.io/github/license/ghul-lang/ghul-cli)](https://github.com/ghul-lang/ghul-cli/blob/main/LICENSE)
[![ghūl](https://img.shields.io/badge/gh%C5%ABl-100%25!-information)](https://ghul.dev)

`ghul` runs a [ghūl](https://ghul.dev) script directly, with no project file.
On Linux a script can start with a `#!` line and run as a command. `ghul repl`
starts an interactive session.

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
writes to standard output, so `1000 4 24 27 30 44 46 100 111 114 115 990 1000ghul compile script.ghul)` runs an llvm build
and `node 1000 4 24 27 30 44 46 100 111 114 115 990 1000GHUL_TARGET=wasm ghul compile script.ghul)` a wasm one.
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
builds for and where its sources are:

```json
{
    "name": "greeter",
    "kind": "program",
    "version": "0.1.0",
    "targets": ["wasm", "llvm"],
    "sources": ["src/**/*.ghul"],
    "requires": { "compiler": ">=71.12.0" },
    "dependencies": { "ghul-runtime": { "version": ">=38.12.0" } },
    "language": { "underscore-access": "private", "default-use": ["Collections"] },
    "diagnostics": { "suppress": ["redundant-semicolon"], "warn-as-error": ["cast-may-throw"] },
    "wasm": { "engine": "node" },
    "llvm": { "optimise": 3, "requires": { "ghul-llvm": ">=1.9.0" } }
}
```

Only `name` is required. The keys are:
- `version`: the version the program is built as, which it reads as
  `Ghul.ENVIRONMENT.program_version`; a build passes it to the compiler as
  `--version`, and `--version <version>` on the command line overrides it.
- `targets`: the targets the project may be built for, `wasm`, `llvm` and
  `dotnet`, most preferred first. `ghul new` writes `["llvm", "wasm"]` on Linux x64 and
  arm64, where ghul-llvm is released, and `["wasm", "llvm"]` elsewhere, unless
  `--target` names others. A build takes the first target listed that the
  machine can build, so a project builds natively on Linux and for wasm
  elsewhere unless `--target` names the other. `dotnet` builds only where the
  machine has .NET.
- `requires`: the oldest compiler release the project was written with, as a
  range. `ghul new` writes a floor (`>=`) for the release in use when it ran.
  Tools are always the newest release, so a floor never holds a newer one
  back: it makes a machine whose compiler is older update it, and a range that
  does not admit the newest release is reported. A compiler named with
  `--compiler` or `GHUL_COMPILER` below the floor is used, with a warning.
  Without `requires`, any release will do.
- `dependencies`: the libraries the project compiles in, as described below.
- `language`: the options that change what the program means:
  `underscore-access`, `global-namespace`, `default-use`, `define` and
  `reflection`. `reflection` says which types a wasm or llvm build describes
  for reflection: `none`, the default; `roots`, the types marked
  `@reflected()` and those their descriptions reach; or `all`. It has no
  effect on a dotnet build, where the .NET runtime describes every type.
- `diagnostics`: the options that change only what is reported: `suppress`,
  `warn-as-error`, `warn` and `warn-as-hint`, each a list of diagnostic names.
- `compiler-options`, `wasm.compiler-options`, `llvm.compiler-options` and
  `dotnet.compiler-options`: an
  escape hatch for a compiler option ghul-cli has no key for, such as an
  experimental one. Each is a list of arguments passed to the compiler as
  written, after the options above: `compiler-options` on every build, then
  the target's own list on that target's builds, so `"compiler-options":
  ["--union-variance"]` turns that option on everywhere. Builds, tests, runs
  and the editor all get them. The compiler reports an option it does not
  know. `-o`, `--output`, `--target`, `--library`, `--library-source`, `-A`,
  `--analyse`, `-a`, `--assembly`, `--reference` and
  `--exclude-runtime-symbols` are refused, since ghul-cli sets them itself. Only the project
  being built passes its lists: a library's are not read, because its
  sources compile inside the project's build.
- `dotnet.invariant-globalization`: `true` runs a dotnet program with
  invariant globalization, so culture-sensitive formatting and comparison
  behave the same on every machine. `false` is the default.
- `wasm`, `llvm` and `dotnet`: what only that target reads. `wasm.engine` chooses what
  runs the module (see "engines and global defaults"). `llvm.optimise` is the
  default optimisation level, and `llvm.requires` names the oldest `ghul-llvm`
  release, as `requires` does the compiler's; `ghul new` writes it for a
  project that builds for llvm. `llvm.collector` is `default` or `parallel`,
  the collector that marks with several threads, for a program that keeps a
  large heap; it costs a small program memory and speed, so it is not the
  default.
- `llvm.link`, `llvm.libraries` and `llvm.library-paths`: native code an llvm
  program links with. `link` lists object files and static archives, each
  passed to the compiler as `--native-input`; `libraries` lists names linked as
  `lib<name>.a`, each passed as `--native-library`; `library-paths` lists
  directories searched for them, each passed as `--native-library-path`.
- `llvm.link-mode`: `static`, the default, or `dynamic`. A program linked
  statically runs on any Linux of its architecture; one linked dynamically is
  linked against the system's glibc and shared libraries, and needs them where
  it runs. Only a program sets it: a library is not linked.
- `llvm.native`: the C libraries the project needs, each under a name of its
  own, checked and linked when a program that uses the project is built, so a
  library project can bring its C dependency with it:

  ```json
  "llvm": {
      "native": {
          "zlib": {
              "soname": "libz.so.1",
              "version": "^1.2.11",
              "file-version": true,
              "libraries": ["z"],
              "install": { "debian": "zlib1g", "alpine": "zlib-dev zlib-static" }
          }
      }
  }
  ```

  `soname` is required: the shared library a dynamically linked program is
  built against, which the dynamic loader checks again when it starts.
  `libraries` are the names linked, `lib<name>`, the first being the one the
  soname names; by default the key itself. `version` is a range of the
  library's release, checked against what pkg-config gives where pkg-config
  is installed and knows the package (`pkg-config` names the package, by
  default the key), or else against the version in the shared library's file
  name where `file-version` says that is the release's, as zlib's is
  (`libz.so.1.3.1`), and otherwise not checked. `install` lists what to
  install, by distribution, for the message a missing library gives.

  In a dynamic link each library is found where the dynamic loader looks, or
  in `llvm.library-paths`, as `ghul-llvm --find-library` finds it, through the
  runtime file its soname names, so the library's runtime package is enough
  (`zlib1g`, not `zlib1g-dev`). In a static link each library must be a
  static archive built for musl, named in `llvm.link` or found in
  `llvm.library-paths`; glibc's own archives are refused, and either problem
  says to link dynamically instead. A library declared by more than one
  project is linked once, and each declarer's range must hold.
- `test`: what `ghul test` adds to the project, and nothing else does:
  `sources`, the globs naming the test sources; `dependencies`, the
  libraries the tests need beyond the project's own, written as
  `dependencies` is; and `snapshots`, a directory inside the project holding
  the program's snapshot cases. A section has `sources`, `snapshots` or both.
  Nothing is assumed: a project without the section has no tests, and
  `ghul test` says what to add. `ghul new` writes
  one naming `tests/**/*.ghul` and the newest release of ghul-testing, with a
  first test in `tests/example_tests.ghul`.
- `wasm.externs`: a JavaScript module whose exported functions supply the
  program's `@extern` functions on wasm. A build copies it beside the output
  and writes `<program>.externs.mjs` there re-exporting it, which the loader
  imports when it runs. A function exported by two modules is an error naming
  both.

Paths in `llvm` and `wasm` are relative to the manifest's directory. A
dependency's own `llvm.link`, `llvm.libraries`, `llvm.library-paths`,
`llvm.native` and `wasm.externs` are carried into every program that compiles
it in, with its paths relative to the dependency's own root.

A key the manifest does not know is an error, never ignored. The keys of the
first version of the manifest, `tools`, `options`, `prefer`, `engine`, `host`
and `compiler-build`, are refused with a message naming what replaced them.

`ghul build` builds the project in the current directory into
`out/<target>/`. `ghul run` builds it and then runs it, passing the arguments
after `--` to the program; `ghul run <script>` still runs a script, project
or not.

`ghul test` builds the project with its `test` section's sources and
libraries added, as a program of its own in `out/<target>/<name>-tests`, and
runs it. The build describes the program's types for reflection (as
`"reflection": "roots"` does, unless the manifest asks for `all`), and runs an
entry of its own, which finds every method and global function marked
`@test()` in the project's own sources with ghul-testing's
`Testing.DISCOVERY` and runs them with `Testing.RUNNER`. The project's own
entry and top-level statements are compiled but not run. The runner writes
TAP version 14 to standard output, and `ghul test` exits with its status: 0
when every test passed, 1 when any failed, and 2 when an argument was not
understood or no test was selected. The arguments after `--` go to the runner:
`--filter <pattern>`, `--shard <i>/<n>`, `--list` and `--format text`. While it
runs, `ghul test` publishes its progress where ghul-test publishes its own,
in `$XDG_RUNTIME_DIR/ghul-test/<pid>.json` and `<pid>.events`;
`GHUL_TEST_NO_PROGRESS` turns that off. `ghul test` builds for wasm and llvm.

Where the `test` section has `snapshots`, `ghul test` also builds the program
itself, as `ghul build` does, and runs it once for each snapshot case: each
directory directly inside the snapshots directory that holds one of the files
below, in name order. A case's files are ghul-test's:

- `run.expected`: what the program prints on standard output. `run.wasm.expected`
  or `run.llvm.expected` stands in for it on that target.
- `run.err.expected`: what it prints on standard error, checked only where
  this file exists.
- `run.exit.expected`: its exit status, 0 where this file doesn't exist.
- `run.in`: its standard input. `run.args`: its arguments, one a line.
- `ignore-space`: compare with runs of spaces and tabs as one space and
  trailing space dropped. Carriage returns are never compared.
- `fixture/`: copied to a scratch directory the program runs in; otherwise it
  runs in the project's directory.

A case with `run.session` or `run.check` is skipped, as ghul-test runs those,
and `*.png.expected` images are not compared. Each case is a TAP test in a
report of its own after the unit tests', and what the program printed is kept
in `out/<target>/snapshots/<case>/` for reading after a failure. The status is
the higher of the two runs'. A program that does not finish in five minutes is
stopped and fails its case.

`ghul test --capture` writes each case's expectations from what the program
does now, rather than comparing, and runs no unit tests. Where the snapshots
directory has no cases it writes one, `default`, so a project's first snapshot
is `ghul test --capture` after adding the key:

```json
"test": { "sources": ["tests/**/*.ghul"], "snapshots": "tests/snapshots" }
```

A project that lists one target builds that one. Where it lists several,
`--target` names the one to build, or failing that `GHUL_TARGET` in the
environment. Otherwise `ghul` builds the first target `targets` lists that the
machine can build: wasm needs nothing at build time, since the run finds
something to run the module under, and llvm needs ghul-llvm, released for
Linux on x64 and arm64. When `ghul` passes over a target it cannot build, it
says what it built for instead in one line; building the first listed, it says
nothing. Where no listed target can be built, it says why for each and builds
nothing. A script, which has no manifest, builds for llvm where ghul-llvm is
released and for wasm elsewhere, unless `GHUL_TARGET` names a target.

### workspaces and collections

Two other kinds describe a directory that owns no sources and builds nothing.
`ghul build` and `ghul run` refuse them, naming the kind.

A `workspace` lists the projects under it in `members`, as paths or globs
relative to its own directory, so an editor that opens the directory can start
one analyser for each:

```json
{
    "kind": "workspace",
    "members": ["cli", "project", "tools/*"]
}
```

A `collection` holds projects that are independent programs rather than parts
of one, such as a directory of examples or test cases:

```json
{
    "kind": "collection"
}
```

Neither carries `targets`, `sources` or `dependencies` of its own, and `name`
is optional. An editor does not analyse the contents of a collection as one
project, and a project nested inside any other manifest's directory belongs to
the nearest manifest above it.

### settings shared by a collection

A collection's `defaults` holds settings every project under it takes, so they
are written once rather than in each project:

```json
{
    "kind": "collection",
    "defaults": {
        "targets": ["llvm", "wasm"],
        "sources": ["*.ghul"],
        "dependencies": { "ghul-runtime": { "version": ">=61.0.1" } },
        "diagnostics": { "warn-as-error": ["null-deref"] }
    }
}
```

`defaults` takes any key a project's manifest takes except `name`, `kind`,
`version`, `members` and `inherit`, which each project writes for itself. A
project under the collection that writes no `name` is named after its folder,
so its manifest can be just `{}`. The manifest is still needed: it is what
makes the folder a project.

A project takes the defaults of the nearest `ghul-project.json` above its own
directory, and only when that manifest is a collection. Any other manifest
found first, a directory holding `.git`, or the root of the file system ends
the search with nothing taken. Only one collection applies: a collection
nested inside another replaces it rather than adding to it.

The project's own settings win:

- an object, such as `dependencies` or `diagnostics`, merges key by key, so a
  project can change one dependency and keep the others;
- any other value, a list included, replaces the inherited one whole: a
  project that writes `suppress` writes the whole list;
- `null` removes an inherited key: `"dependencies": { "ghul-raster": null }`;
- `"inherit": false` takes nothing from the collection.

Paths in the defaults, such as a dependency's `path`, are relative to the
collection's directory; `sources` globs are relative to each project's. A
problem in an inherited setting is reported against the collection's file, as
`defaults.<key>`. `ghul project show` prints a project's manifest with the
defaults applied, as a build reads it.

The manifest of a dependency is read as it is written: a library takes no
defaults from the project that uses it.

## engines and global defaults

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

### compiler hosts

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

### hello world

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

### native executables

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

### builds for .NET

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

### Rosetta Code solutions

`ghul rosetta <task>` fetches a solution from
[ghul-rosetta-code](https://github.com/ghul-lang/ghul-rosetta-code) into a project, named by the
task's slug as it appears in the repository's `tasks/` and in its address on ghul.dev, such as
`100-doors`. A task solved more than one way is named with the part as well,
`accumulator-factory/02-widening-from-integer-to-float`, and naming the task alone lists its
parts. The project goes into a directory of that name, or the one given after it.

The repository's index says what the solution needs, and everything is fetched at the commit
the index was made from: its source into `src/`, and any file it reads beside the manifest,
which is where it is run from. The manifest lists the targets the solution passes on: `llvm`
where it builds and passes as a native executable, and `wasm` where it runs as WebAssembly. `ghul rosetta` prints the
`ghul run` that runs it, with its command-line arguments where it takes any.

The files the repository tests the solution with are fetched into the snapshot case
`tests/snapshots/default/`, and the manifest's `test` section names that directory, so
`ghul test` checks the program against what the repository expects of it. The manifest
also carries the diagnostic options the repository builds its solutions with, where the
index gives them.

```sh
ghul rosetta 100-doors
cd 100-doors
ghul run --target llvm
ghul test --target wasm
```

## tools for editors

Two commands exist for editors and other tools that analyse a project the
way its build compiles it, rather than for building it:

```sh
ghul project response-file --output <path> [--source-globs <path>] [--target <name>] [--compiler-host <host>]
ghul project compiler [--json] [--compiler-host <host>]
ghul project show
```

`ghul project response-file` writes the options a build passes the compiler,
one flag a line with its value, without the output or the project's own
sources: the client passes it to the compiler as `@<path>`. A wasm build's
runtime library is in it too, as its `--library-source` declaration and its
files. `--source-globs` also writes the manifest's source globs, one a line
and relative to the manifest, for the client to expand and watch.
Where the manifest lists more than one target, `--target` names the one,
or failing that `GHUL_TARGET`, and otherwise the target is chosen as a build
chooses it, the first listed that can be built, except that wasm counts as buildable without
Node.js, since an editor analyses the project rather than running it.

`ghul project compiler` prints the command that runs the compiler the
project builds with, installing it first if need be, as the only line on
standard output. It is chosen as `ghul build` chooses it, so it is the newest
installed that the project's `requires` admits, and a compiler older than that
is updated first. Unless a host is named, it is the compiler built for llvm on
Linux x64 and arm64, which serves analysis from 71.11.5, and elsewhere the wasm-built compiler run by Node.js,
which serves analysis from 66.1.0. The program is named by its full path where `PATH` finds it, so
a client started with a different `PATH` runs the same one. `--json` prints
the command as a JSON array of strings, the program first, for a client to
start as it stands rather than splitting a command line.

`--compiler-host` (`auto`, `dotnet`, `llvm`, `wasm` or `native`) chooses how
the compiler is run, for both commands, over `defaults.compiler-host`: an
editor passes its own setting, and `auto` leaves the choice to the
configuration and then to `ghul`.

Both report a manifest's problems on standard error and exit non-zero.

`ghul project show` prints the manifest in the current directory as a build
reads it, with the defaults of any collection above it applied (see
[settings shared by a collection](#settings-shared-by-a-collection)), as JSON
on standard output, and names the collection it took them from on standard
error. A tool that needs a project's settings reads them from here, or through
the `ghul.project` library's `PROJECT_LOADER.read_manifest`, rather than
parsing `ghul-project.json` itself.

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

### submitting a cell

The session submits a cell when you finish a line that is an expression or a
call, and then shows the value. So you can write a short program as one cell
that ends on the value you want:

```plaintext
1> let x = 123
 | let y = 2
 | x * y
246
```

The session keeps the cell open after a line that finishes a `let`, an
assignment or a definition, because those lines set something up for the
lines that follow. The `|` prompt stays and the next line joins the same
cell. The session also keeps the cell open when:

- an `if`, `case`, loop or `try` written over several lines closes
- a line leaves something open: a block with no closing keyword, an open
  bracket, or an operator with nothing after it
- a line ends in a `\` on its own. The session drops the `\`. A `\` that
  ends a longer operator, such as `/\`, is part of the code.

A blank line submits the cell. So does a line that holds only `.`, and so
does Alt-Enter from any line of the cell.

If no further typing can make the text valid, the session submits it as soon
as every block it opens is closed, and reports its errors then. This means
the session reports a mistake inside an `if`, a loop or a definition after
you close the block, and the closing lines stay part of the same cell.

### seeing a value

A cell that ends on a value shows the value, so `names` above needs no
`write_line`. A cell that ends on a statement shows nothing.

A cell that you end with a blank line after a construct written over several
lines also shows nothing, because a construct like that usually does something
rather than produce a value. End the cell with `.` or Alt-Enter to see its
value:

```plaintext
3> if names.count > 2 then
 |     "several"
 | else
 |     "few"
 | fi
 | .
several
```

To show a value from partway through a cell, call `display` with it. It is
written the same way as a cell's value, at the point the cell reaches the call.
In a notebook, `display(value, id)` shows the value under an id, and
`update_display(value, id)` replaces what that id shows. A terminal cannot
redraw a line it has already written, so there `update_display` writes the new
value as another line. `display` and `update_display` come from the ghūl
runtime, so a session offers them when its compiler ships ghul.runtime
21.11.0 or newer.

In a notebook, a value that offers an image through `Ghul.Renderable`, such as
a ghul.raster `IMAGE`, shows as that image beside its text.

### cell numbers

The prompt shows the number of the next cell. Every cell you submit takes a
number, including a cell that does not compile. A command such as `:cells`
takes no number.

Messages name a cell by its label, `cell-3` for the third cell. Code names
the same cell `cell3`, so `cell3.x` is the third cell's `x`.

`:cells` lists the cells so far. For each cell it shows the first line and
how the cell ended: `ok`, `failed`, `threw` or `interrupted`. `:cells 3`
shows the whole of the third cell.

`:rerun 3` submits the text of the third cell again as a new cell with its
own number. `:cells` lists the new cell as a rerun of 3.

`:rerun 3..` submits the third cell again, and then every later cell that ran
to the end the first time, in order. It skips the cells that failed, threw or
were interrupted, and it stops at the first cell that does not run to the end
this time. Use it after you redefine something that later cells used: it
brings those cells up to date.

`:edit 3` puts the text of the third cell at the next prompt, where you can
change it and submit it as a new cell.

### imports

Every cell gets the compiler's default imports (`use default`), so it can use
`write_line`, the pipes and the collections with no `use`. `ghul repl
--no-default-use` leaves them out. A `use` that you type applies to every
later cell, as a definition does:

```plaintext
1> use IO.Path.combine
 | combine("a", "b")
a/b
```

### redefining a name

A new definition of a name replaces the old one for the cells that follow.
It does not change cells that have already run: they keep the definition
they were compiled with. The new definition can have a different type, so
`let x = 41` and a later `let x = "now a string"` both work.

A new definition can read the value it replaces. After `let x = 10, y = 20`,
the cell `let x = x + y` makes `x` 30.

### errors

The session shows an error or a warning with the line it points at, and puts
carets under the part it means. At a terminal with colour, errors are red and
warnings are yellow. When the same message applies at several places on one
line, the session shows the message once with a caret under each place:

```plaintext
5> nope + nope
cell-5: 1,1..1,5: error: symbol not found: nope
 1 | nope + nope
   | ^^^^   ^^^^
```

### editing

At a terminal you edit the whole cell in place, however many lines it has.

| key | what it does |
| --- | --- |
| Up, Down | move between the lines of the cell, and into history past its first or last line |
| Enter on the last line | submit the cell, or start a new line if the cell stays open |
| Enter on an earlier line | start a new line there |
| Alt-Enter | submit the cell from any line, and show the value it ends on |
| Backspace at the start of a line | join the line to the line above |
| Home, End, or Ctrl-A, Ctrl-E | go to the start or the end of the line |
| Ctrl-Left, Ctrl-Right, or Alt-B, Alt-F | move by a word |
| Ctrl-U, Ctrl-K | delete to the start or the end of the line |
| Ctrl-W | delete the word before the cursor |
| Ctrl-L | clear the screen |
| Tab | complete the name at the cursor |
| Shift-Tab | show what the name at the cursor is, as `:hover` does |
| Ctrl-D in an empty cell | leave the session |

The session indents each new line for you. A line that opens a block makes
the next line start four spaces further in. These lines open a block: a line
that ends in `is`, `then`, `else`, `do`, `try` or `=>`, a `case` or `catch`
line, and a line with an open bracket. A line that starts with `si`, `fi`,
`od`, `esac`, `yrt`, `else`, `elif`, `when`, `catch` or `finally` moves back
out as you type the word. Backspace in the indent of a line removes one whole
step. After that, the session leaves the indent of that line to you.

The session takes a pasted block as it is, with its own indentation and its
blank lines.

### history

Up from the first line of a cell, and Down from the last line, step through
earlier cells. The session brings each one back whole. History includes the
cells of earlier sessions. The session keeps the last thousand cells in
`$XDG_STATE_HOME/ghul-cli/history`, or in `~/.local/state/ghul-cli/history`
when `XDG_STATE_HOME` is not set.

### completion

Tab completes the name at the cursor from everything the session has defined.
When more than one name fits, Tab writes in the part the names share and
lists them below the cell.

Tab again opens the list so that you can choose from it. Tab, Right and Down
move to the next name. Shift-Tab, Left and Up move back. The session writes
each name into the cell as you move to it. Enter keeps the name. Escape
restores what you typed. Any other key keeps the name and carries on typing.

### Ctrl-C

At the prompt, Ctrl-C sets aside the cell you are typing. The text stays on
the screen marked `^C`, and a new prompt with the same number replaces it.
The session did not submit the cell, so the cell takes no number and `:cells`
does not list it. Up brings it back from history. With nothing typed, Ctrl-C
does nothing.

While a cell is running, Ctrl-C interrupts it and brings the prompt back. The
session keeps everything it has defined, including the definitions of the
interrupted cell. .NET cannot stop a running thread from outside, so the
session abandons the cell rather than ending it. The cell might keep running
in the background, using a core or writing output, until it finishes or the
session ends.

### commands

`:help` lists the commands. `:reset` starts a new session. `:quit` leaves.

`:complete TEXT` lists what could follow TEXT. `:hover TEXT` shows what the
end of TEXT names. Both know everything the session has defined:

```plaintext
1> let answer = 41
 |
2> :complete ans
answer
2> :hover answer
answer: int
```

`:type EXPRESSION` shows the type of an expression without running it:

```plaintext
2> :type [answer, 1] |> map(n => "{n}")
Pipe[string]
```

A submission that ends on a value shows the value after the type of the
expression it ended on, as `:type` would show it:

```plaintext
3> let x = {i for i in 0..5}
4> x
Pipe[int]: [0, 1, 2, 3, 4]
5> x |> count()
int: 5
```

`:types off` shows values without their types, and `:types on` shows them
again. Where the analyser cannot answer, the value is shown alone.

`:complete`, `:hover` and `:type` need `ghul.compiler` 59.9.0 or newer. With
an older compiler, each one says that it is not available, and values are shown
without their types. The first time you use one, or a submission first ends on
a value, the session starts a compiler in analysis mode, which takes a second
or two. After that an answer takes tens of milliseconds, or a little longer
straight after a cell, because the analyser reads the new cell first.

`:ref FILE` makes an assembly available to every later cell. `:nuget PACKAGE`
does the same for a NuGet package and everything the package depends on. It
uses the latest stable release unless you write a version after the name.
Call a C# extension method as the static method it is:

```plaintext
1> :nuget Humanizer.Core 2.14.1
restoring Humanizer.Core...
referenced Humanizer
1> Humanizer.StringHumanizeExtensions.humanize("some_long_identifier")
some long identifier
```

To restore a package, the session runs `dotnet publish` on a small project
that references it, so the first package takes a few seconds. `:reset` starts
a session with no references.

`:save FILE` writes the cells that ran to the end to FILE, each after a
`// cell N` line. `:load FILE` submits the cells in FILE in order, each as a
new cell, and stops at the first cell that does not run to the end. `:load`
submits a file with no `// cell N` lines as one cell.

### colour

The session colours what you type as you type it. It uses the colours that
ghul.dev and the playground use: VS Code's Dark+ on a dark background and
Light+ on a light background.

The session asks the terminal for its background colour. If the terminal does
not answer, the session reads `COLORFGBG`. If neither gives an answer, the
session uses the dark colours. `ghul repl --theme dark`, `--theme light` or
`--theme none` chooses the colours for it.

`COLORTERM` and `TERM` decide between 24-bit colour, the 256-colour palette
and the standard sixteen colours. The session uses no colour when `NO_COLOR`
is set, or when the input or the output is not a terminal.

### input from a pipe or a file

When the input is not a terminal, the session reads it a line at a time, with
no editing. The rules for submitting a cell are the same, with one
difference: a construct written over several lines submits the cell when it
closes. A `.` line and a line that ends in `\` work as they do at a terminal.

### speed

The session starts one compiler before the first prompt and keeps it running,
so the compiler warms up while you type. The first cell takes most of a
second. After that, a cell takes a few tens of milliseconds from Enter to its
answer. That time includes the check for whether the line finishes the cell.

`ghul repl --no-server` starts the compiler again for each cell, which takes
about a second a cell. The session switches to this by itself, and says so
once, if the running compiler fails or stops answering.

### how a session is built

The session compiles each cell as its own small library and loads it. A later
cell can use the types, functions and variables of the cells before it,
including the ones whose names start with `_`. A member whose name starts
with `_` stays private to its class, as it does in any ghūl program. A later
cell can also add to a type from an earlier cell with `partial` or `impl`.

The session needs `ghul.compiler` 59.8.0 or newer, and says so if an older
compiler is installed. Names that start with `_` cross cells only with
`ghul.runtime` 21.4.0 or newer.

Three packages make up the REPL:

- [`ghul.repl`](https://github.com/ghul-lang/ghul-cli/blob/main/repl/README.md)
  is the session: the cells it has accepted, the imports each new cell needs,
  and the names each compiled cell exports. It compiles nothing and runs
  nothing, so a browser page or a notebook kernel can use it with its own
  compiler.
- [`ghul.repl.host`](https://github.com/ghul-lang/ghul-cli/blob/main/host/README.md)
  compiles cells with the installed compiler, loads them and runs them in
  the current process. `ghul repl` uses it, and so can another program.
- [`ghul.jupyter`](https://github.com/ghul-lang/ghul-cli/blob/main/jupyter/README.md)
  is a Jupyter kernel built on both.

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

## building from source

```sh
dotnet tool restore
dotnet build
dotnet test unit-tests
./tests/smoke.sh
```
