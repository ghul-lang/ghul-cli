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

On Linux, a script that starts with a `#!` line runs as a command:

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

If the script doesn't have a `#!` line, pass it to `ghul` by name:

```sh
ghul greet.ghul world
```

If a script doesn't declare a namespace, the compiler gives it the default
imports (`use default`). The script can then use `write_line`, the pipes and
the collections without writing any `use` lines. This needs `ghul.compiler`
60.2.0 or newer. With an older compiler, you need to write the `use` lines
yourself.

## installing

Install `ghul` with the install script for your platform. If you already
use .NET, you can install it as a .NET tool instead (see
[as a .NET tool](#as-a-net-tool)).

`ghul` needs `git`, which it uses to fetch the libraries it builds with. If
the machine doesn't have `git`, the install script prints a warning.

### with the install script

On Linux and macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/ghul-lang/ghul-cli/main/install.sh | sh
```

On Windows, in PowerShell:

```powershell
irm https://raw.githubusercontent.com/ghul-lang/ghul-cli/main/install.ps1 | iex
```

This installs `ghul` as a native executable. It is built for:

- Linux on x64 and arm64, which includes the Raspberry Pi 4 and 5
- macOS on Apple silicon
- Windows on x64 and arm64

On Linux and macOS, the install script puts the tool in `~/.local/opt/ghul`
and links it from `~/.local/bin/ghul`. On Windows, it puts the tool in
`%LOCALAPPDATA%\ghul` and adds that directory to your `PATH`.

`sh install.sh --help` and `install.ps1 --help` list the options, and
`--dry-run` shows what the script would do without doing it. Each script finds
the latest release through the GitHub API. If the API refuses, which it can do
when an address has made too many requests, the script reads the release page
instead.

To update `ghul` in place, run `ghul update`.

### as a .NET tool

If you have the .NET 10 SDK, you can install `ghul` as a .NET tool:

```sh
dotnet tool install -g ghul.cli
```

Once `ghul` is installed this way, it needs the .NET runtime to run. It does
everything the native executable does, and also:

- runs the REPL on macOS and Windows, with `:ref` and `:nuget` for .NET
  assemblies and packages
- runs the Jupyter kernel's cells on .NET, on every platform

To update `ghul`, run `dotnet tool update -g ghul.cli`.

### the compiler

Neither installation includes a compiler, so `ghul` and the compiler can't
fall out of step. The first time `ghul` needs a
compiler, it downloads one into `~/.cache/ghul-cli/compilers`. If
`$XDG_CACHE_HOME` is set, the cache is `$XDG_CACHE_HOME/ghul-cli` instead.
You don't need to set anything else up.

`ghul` chooses the same compiler whichever way you installed it:

- On Linux x64 and arm64, it uses the native compiler, an executable built
  from ghūl source. It doesn't need Node.js.
- Everywhere else, it uses the wasm-built compiler, which runs under Node.js.
  Every release publishes this compiler as a single archive that works on
  every platform. `ghul` runs it with the Node.js on your `PATH`, or with the
  one `ghul install node` fetched.

`ghul` uses the compiler that runs on .NET only when you name it, and for
builds for the dotnet target (see
[compiler hosts](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md#compiler-hosts)).

`ghul` keeps one directory under `compilers` for each way of running the
compiler: `dotnet`, `wasm`, and `llvm`, which holds the native compiler. A
`native` directory holds a Native AOT compiler from an older `ghul`.
Several compiler versions can be installed at once. Unless you name a
version, `ghul` uses the highest one installed.

### targets

`ghul` builds projects for these targets:

- native, on Linux x64 and arm64. A native build links an executable with
  `ghul-llvm`. `ghul` fetches `ghul-llvm` the first time a build needs it.
- wasm, on every platform. A wasm build runs under Node.js 22.19 or later on
  the 22 line, 24.15 or later on the 24 line, or 25 or later. If the machine
  doesn't have a suitable Node.js, `ghul` fetches one the first time a wasm
  run needs it, as `ghul install node` does. On Linux the install script
  doesn't fetch Node.js, since ghul builds native programs there;
  `install.sh --node` fetches it at install time.
- dotnet, on a machine where .NET is installed (see
  [builds for .NET](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md#builds-for-net)).

native and wasm builds fetch ghul-runtime with `git`.

A script is a file you run with `ghul script.ghul`, a file that starts with
`#!/usr/bin/env ghul`, or source read from standard input. `ghul` chooses a
script's target like this:

1. If `GHUL_TARGET` names a target, `ghul` builds for that target.
2. Otherwise, on Linux x64 and arm64, `ghul` builds for native. It fetches
   `ghul-llvm` the first time, as it does for a project. If `ghul-llvm` is
   released for the platform but `ghul` can't fetch it, `ghul` runs the
   script on wasm instead and says why on standard error.
3. Everywhere else, `ghul` builds for wasm.

`ghul` compiles a script once for each target and keeps the result. If the
script hasn't changed, `ghul` runs that result without using the network,
even after you update `ghul`, the compiler or a library. If you rename the
script, `ghul` compiles it again, because the messages for failed asserts and
unhandled exceptions name its file. When a script compiles cleanly, `ghul` doesn't
print anything about it.

Programs built for native and wasm can use almost all of the ghūl runtime
library. A program that needs a .NET API these targets don't support yet can
build for the dotnet target.
[ghul.dev/webassembly.html](https://ghul.dev/webassembly.html) lists what the
wasm target supports.

### the REPL

On Linux x64 and arm64, `ghul repl` compiles each cell to native code and
runs it in a host process that keeps every earlier cell loaded. The session
needs `ghul-llvm`, which `ghul`
fetches the first time. Ctrl-C stops a running cell and keeps the session
open, and completion and hover work.

If you installed `ghul` as a .NET tool, `ghul repl` runs the cells on .NET
instead, on every platform. `ghul repl --target native` starts the native
session there.

### Jupyter

`ghul jupyter install` installs a [Jupyter](https://jupyter.org) kernel, so
you can run ghūl in a notebook. The kernel runs cells the way `ghul repl`
does: on Linux x64 and arm64 it compiles them to native code, without .NET.
A cell's value shows as text, with an image beside it if the value has one,
such as a ghul.raster image. `display` and `update_display` show values the
same way while a cell runs, and a line of output written as `<<image path>>`
shows that PNG, JPEG or GIF file. The native kernel doesn't show a sequence
of tuples as an HTML table yet: it shows it as text.

If you installed `ghul` as a .NET tool, the kernel runs cells on .NET
instead. `ghul jupyter --target native install` installs the native kernel
there. `ghul jupyter uninstall` removes the kernel.

## commands

```sh
ghul [--no-cache] [--] <script> [args...]   # run a script (see below)
ghul run [--no-cache] <script> [args...]    # run any file as a script
ghul compile [--no-cache] <script.ghul>     # compile, and print the path to the result
ghul new <name> [--target <names>]           # create a project to build and run
ghul add <name> [<git-url>]                  # depend on the newest release of a library (writes ^newest)
ghul rosetta <task>[/<part>] [<directory>]  # fetch a Rosetta Code solution as a project
ghul build [--target <name>] [--debug] [--optimise <0-3>] [--emit <asm|ll>] [--code-generator <llvm|ghul>] [overrides]  # build the project in this directory
ghul run [--target <name>] [--debug] [--optimise <0-3>] [--code-generator <llvm|ghul>] [overrides] [-- args...]  # build, then run it
ghul test [--target <name>] [--debug] [--optimise <0-3>] [--code-generator <llvm|ghul>] [--capture] [overrides] [-- runner args...]  # build the project with its tests, then run them
ghul project response-file|compiler|show    # what editors read; show prints the manifest a build reads
ghul install <compiler|wasmtime|node|llvm>  # install or update a component
ghul update [--check]                       # update ghul, every installed tool, and this project's libraries
ghul cache clear                            # empty the compiled-script cache
ghul repl [--no-server] [--no-default-use]  # start an interactive session
ghul jupyter [--target <name>] install|uninstall  # install or remove the Jupyter kernel
ghul version                                # print the versions of ghul and ghul.compiler
ghul --help, or -h after ghul or any command  # print the usage
```

### running a script

When you don't give a command, `ghul` runs the file only if it looks like a
script. A script is a file whose name ends in `.ghul`, or an executable file
that starts with `#!`. For any other file, `ghul` refuses and tells you to
use `ghul run`.

`ghul run` runs the file you give it, whatever the file looks like. A
`#!/usr/bin/env ghul` line runs the script this way.

If your script is named `run`, `new`, `compile`, `cache`, `install-compiler`,
`update` or `version`, write `ghul -- <name>` to run it.

To read the source from standard input, write `-` in place of the script.
This works for running and for compiling:

```sh
echo 'entry() is IO.Std.write_line("hi") si' | ghul -
curl -fsSL https://example.com/greet.ghul | ghul -
```

`--no-cache` makes `ghul` compile the script again, even if the cache already
holds a build of it. The new build uses the newest compiler and libraries on
the machine. Write the option before the script, or before `run` or
`compile`. Use it when a cached build looks wrong. `ghul cache clear` empties
the whole cache.

### compiling a script

`ghul compile` builds the script exactly as running it would, into the same
cache entry, and prints the path to the file that runs. For a wasm build,
that file is the loader, which you run with `node`. For a native build, it is
the executable. `ghul compile` installs the compiler first if it needs to,
and it doesn't run the result.

The path is the only thing `ghul compile` writes to standard output. So
`$(ghul compile script.ghul)` runs a native build, and
`node $(GHUL_TARGET=wasm ghul compile script.ghul)` runs a wasm one. The
compiler's messages go to standard error.

### installing components

`ghul install compiler` installs `ghul.compiler` into `ghul`'s own compiler
store, so that your first script doesn't have to wait for the install. It
installs the compiler this machine uses:

- on Linux x64 and arm64, the native compiler
- everywhere else, the wasm-built compiler, which runs under Node.js. If the
  machine doesn't have Node.js, `ghul` fetches it first.

`ghul` installs the managed compiler, the one that runs on .NET, only when you
ask for it: with `--compiler-host dotnet`, or by setting
`defaults.compiler-host` in the configuration file (see [compiler hosts](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md#compiler-hosts)),
which replaces the built-in choice. If the store already holds a managed
compiler or a Native AOT compiler, `ghul install compiler` keeps it up to
date.

`ghul install compiler` installs the latest release. If the latest release
is already installed, it doesn't install anything. You can't choose a version here. A
project gives the versions of the libraries it uses in its manifest's
`dependencies`, and [which version a build uses](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md#which-version-a-build-uses)
says how `ghul` chooses among them.

`ghul` downloads the native and wasm-built compilers from the
[compiler's GitHub releases](https://github.com/ghul-lang/ghul/releases), and
installs the newest release that has a compiler for this machine. It downloads
the managed compiler from nuget.org, which can list a new version some hours
later. To use a mirror or an offline network, set `GHUL_COMPILER_FEED` to the
URL of another NuGet feed. `ghul` then reads the newest version of every
compiler from that feed.

`ghul install compiler --llvm` installs the native compiler, whatever
`defaults.compiler-host` is set to. That compiler builds only for the `wasm` and
`native` targets. `--compiler-host native` has the same effect. This compiler is
published for Linux on x64 and arm64.

`ghul install-compiler` and `ghul install-compiler --llvm` still work. They
print a note giving the new spellings: `ghul install compiler` and
`ghul install compiler --llvm`.

`ghul install llvm` installs `ghul-llvm`, the tool a native build links with.
It doesn't need a compiler, and it installs the newest release. `ghul-llvm`
supports Linux on x64 and arm64.

`ghul install wasmtime` installs the wasmtime host, which runs wasm programs
where there is no Node.js. If a run needs wasmtime and doesn't find it,
`ghul` downloads the latest release first.

`ghul install node` downloads a Node.js distribution from nodejs.org into the
cache, so you can use the node host without installing Node.js for the whole
system. `ghul` takes the newest LTS release that can run the wasm target. If
no LTS release can, it takes the newest release. It checks the download
against the release's published checksums.

### updating

`ghul update` updates a `ghul` that was installed with the install script
to the latest release. It checks the release's own install script against
the published sha256 and then runs it, so the new tool goes in the same way
a fresh install puts it in place. If `ghul` was installed as a .NET tool,
`ghul update` tells you to run `dotnet tool update -g ghul.cli` instead.

`ghul update` then updates every component that is installed: each compiler,
ghul-llvm, ghul-runtime, Node.js and the wasmtime host. Scripts you write or
change after that are built with the new versions. A script that hasn't
changed keeps the build it has. It leaves a component that isn't
installed alone, and doesn't mention it.

If you run `ghul update` in a project's directory, it also fetches the newest
releases of the project's libraries that the versions in its manifest allow,
and the heads of any branches the manifest names. Builds don't look for newer
releases themselves: they use what is on the machine, and fetch only what is
missing. `ghul update` doesn't change the manifest.

If one update fails, `ghul update` reports it, continues with the others, and
exits with a non-zero status. `ghul update --check` reports what has a newer
release, and doesn't change anything.

Sometimes a release doesn't have an arm64 archive, because its arm64 build
failed. On arm64, `ghul update` and `install.sh` then install the newest
release that does have an arm64 archive. If you already have that release,
`ghul update` keeps it, and tells you that the latest release doesn't have a
build for your machine.

To use a mirror, set `GHUL_CLI_API` and `GHUL_CLI_RELEASES`, as for
`install.sh`. `GHUL_CLI_RELEASES_INDEX` names the list of recent releases
that `ghul update` and `install.sh` read. `GHUL_CLI_LATEST` names the page that
redirects to the latest release, which `ghul` reads when the API refuses.

Every message `ghul` prints about its own work begins with `ghul: `.

## projects

A directory that holds a `ghul-project.json` file is a project. The file is
the project's manifest. It gives the project's name, says whether the project
is a program or a library, and lists the targets it builds for and where its
sources are.

`ghul new` creates a project, and `ghul run` builds and runs it:

```sh
ghul new hello
cd hello
ghul run      # on Linux, builds into out/native/ and runs the executable
```

`ghul new --target` takes `wasm`, `native`, or both separated by a comma. The
first target listed is the one a build uses, unless you name another. If you
don't give `--target`:

- On Linux x64 and arm64, where ghul-llvm is released, `ghul new` writes
  `native,wasm`. A build is then native, and `ghul run --target wasm` builds
  the same project for WebAssembly and runs it under Node.js.
- Everywhere else, `ghul new` writes `wasm,native`, and a build is for wasm.

A manifest that already exists keeps the order it lists.

The new directory holds the manifest, `ghul-project.json`; a
`src/main.ghul` whose entry writes `hello`; and a `.gitignore` for `out/`.
`ghul new` refuses to use a directory that already exists and isn't empty.
The program is:

```ghul
use IO.Std.write_line

entry() is
    write_line("hello")
si
```

The first build installs the compiler and fetches the libraries. Later builds
reuse them. The compiler doesn't give a project's sources any implicit
imports, so each source file needs to `use` what it calls, or start with
`use default` to get `write_line`, the pipes and the collections.

[Projects](https://github.com/ghul-lang/ghul-cli/blob/main/docs/projects.md)
describes the manifest, libraries, tests, workspaces and collections, and
`ghul rosetta`, which fetches a Rosetta Code solution as a project.

## targets and engines

To run a wasm program, `ghul` needs an engine: wasmtime, or Node.js running
the loader the compiler writes. `ghul` uses Node.js unless the project's
manifest or your global configuration file names wasmtime.

[Engines and global defaults](https://github.com/ghul-lang/ghul-cli/blob/main/docs/targets.md)
describes how `ghul` chooses the engine and the compiler host, the global
configuration file, native executables and builds for .NET.

## tools for editors

`ghul project` has commands that editors and other tools use to analyze a
project the same way its build compiles it.

[Tools for editors](https://github.com/ghul-lang/ghul-cli/blob/main/docs/editor-tools.md)
describes them.

## the REPL

`ghul repl` starts an interactive session. You type a cell, and the session
compiles and runs it. Everything the cell defines stays available to the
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

[The REPL](https://github.com/ghul-lang/ghul-cli/blob/main/docs/repl.md)
describes submitting cells, values, editing, history, completion and the
session's commands.

## how it works

`ghul` compiles a script once for each combination of script content and
target, and caches the result under `~/.cache/ghul-cli/scripts`. When you run
a script that hasn't changed, `ghul` runs the cached build. It doesn't look
for newer versions of anything first. After `ghul update` brings in a newer
compiler, ghul-runtime or `ghul-llvm`, `ghul` compiles each script again once,
the next time you run it. If you set `GHUL_COMPILER` or
`GHUL_LLVM`, `ghul` keeps a separate build for each value.

To compile a new or changed script, `ghul` uses the newest compiler,
ghul-runtime and `ghul-llvm` already on the machine. It uses the network only
to fetch one that is missing. `ghul update` fetches newer versions.

`ghul` passes everything after the script path to the script as its
command-line arguments. The script's exit code becomes `ghul`'s exit code.

`ghul` holds a file lock while it installs the compiler, and another while it
compiles a script. When several scripts start at once, one process does each
piece of work and the others wait for it, so no process reads a half-written
result.

`ghul` doesn't have options for reference assemblies. A script can use any
assembly that `ghul.compiler` finds by itself.

[CONTRIBUTING.md](https://github.com/ghul-lang/ghul-cli/blob/main/CONTRIBUTING.md)
says how to build and test ghul-cli from source.

## third-party code

For the Jupyter kernel, the native executable includes
[NetMQ](https://github.com/zeromq/netmq), under the LGPL 3.0 with the ZeroMQ
static linking exception, and [AsyncIO](https://github.com/somdoron/AsyncIO),
under the MPL 2.0. Neither is modified, and their source is at those links.
