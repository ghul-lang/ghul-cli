# engines and global defaults

To run a wasm program, `ghul` needs an engine for the WebAssembly module:
wasmtime, or Node.js running the loader the compiler writes. `ghul` chooses
the engine like this:

1. If the project manifest's `wasm` section names an engine, `ghul` uses
   that one: `"wasm": { "engine": "wasmtime" }` or
   `"wasm": { "engine": "node" }`.
2. Otherwise, if your global configuration file,
   `~/.config/ghul/config.json`, names a default engine, `ghul` uses that:

   ```json
   { "defaults": { "engine": { "wasm": "wasmtime" } } }
   ```

3. Otherwise, `ghul` uses Node.js, which runs these builds faster than
   wasmtime. If the machine doesn't have a Node.js that can run the wasm
   target, `ghul` fetches one first, as `ghul install node` does.

`ghul` uses wasmtime only when the manifest or the global file names it, and
downloads wasmtime if it is missing. When the manifest or the global file
names an engine, `ghul` uses that engine and never swaps it for another. The
global file never overrides an engine that a project names itself.

The global file holds only `defaults`, and `defaults` holds only `engine`
and `compiler-host`. If the file has any other key, `ghul` reports an error
that names the key. `ghul` refuses `defaults.prefer` and `defaults.host`: a
project builds the first target it lists, and the engine comes from
`defaults.engine`.

When a run chooses wasmtime and doesn't find it, `ghul` downloads the newest
release first, as it downloads the compiler on first use.
`ghul install wasmtime` does the same ahead of time. `ghul update` updates
`ghul` itself and every component that is already installed, and if you run it
in a project's directory, the project's libraries.

The compiler's messages go to standard error. If a build fails, `ghul` exits
with the compiler's exit status. A build uses the newest `ghul.compiler` that
is installed. A manifest can't pin the compiler version: `ghul` refuses a
manifest that has a `compiler` key.

## build options

`--debug` builds with debug information into `out/<target>-debug/`, beside
the ordinary build rather than over it. `ghul run --debug` runs that build.

`--optimise <0-3>` sets the native target's optimization level. Without it, the
level is 2, or 0 for a debug build. If you choose a level other than that
default, `ghul` adds `-O<n>` to the output directory's name, as in
`out/native-O3/` or `out/native-debug-O2/`. The manifest's `native` section can
set a default level, `"native": { "optimise": 3 }`, and `--optimise` on the command
line overrides it. Choosing a level needs ghul.compiler 65.16.0 or newer.

`--code-generator <llvm|ghul>` chooses what generates the machine code of a
native build, as described in
[ghūl's own code generator](#ghūls-own-code-generator).

## the wasm target

A build for the `wasm` target writes a WebAssembly module, and the compiler
writes a JavaScript loader beside it. The module runs under Node.js 22.19 or
later on the 22 line, 24.15 or later on the 24 line, or 25 or later. `ghul`
checks the Node.js version before running the module. Node.js 23 can't run
it.

A wasm build compiles one library into the program: ghul-runtime, which
`ghul` fetches from Git into `~/.cache/ghul-cli/libraries`. ghul-runtime has
two sets of sources: the core, which gives the built-in types their members,
and the runtime, which supplies the pipes and the rest of `Ghul`.

ghul-runtime has releases of its own, so a project declares it in its
`dependencies`. `ghul new` writes this for you:

```json
"dependencies": {
    "ghul-runtime": { "version": ">=31.0.0" }
}
```

`ghul` knows where ghul-runtime's repository is, so you only need to give a
version. The version is a range, as for any dependency
([which version a build uses](#which-version-a-build-uses)). `>=` sets a floor and accepts a newer major
version, while `^` stops before the next major version. `>=0.0.0` accepts any
release. To use a checkout instead of a release, give a `path`.

If a project for wasm or native doesn't declare ghul-runtime, `ghul` refuses to
build it. The message gives the line to add.

If a library needs a newer compiler than the one installed, the compile fails
with the compiler's own error. Run `ghul update` to bring the compiler up to date.

A script isn't a project and doesn't declare anything. `ghul` builds a script
with the newest release of ghul-runtime on the machine, and fetches the newest
release only if the machine doesn't have one. `ghul update` fetches a newer
release for later builds.

### other libraries

Every other entry in `dependencies` names a source library that a wasm build
compiles in after ghul-runtime. A source library is a directory that holds a
`ghul-project.json` listing `wasm` among its targets. You declare it either
with a `path`, or as a `git` repository at a `version`. `ghul` fetches a
`git` library into the same cache as ghul-runtime.

A `version` can be written as:

- a bare release, `1.2.3`: exactly that release
- `^1.2.3`: at least that release, and below the next major version. For a
  library that hasn't reached 1.0.0, `^0.2.3` stops before the next minor
  version, `0.3.0`
- `~1.2.3`: at least that release, and below the next minor version
- `>=1.2.3`: at least that release

To use a branch instead of a release, write `branch` in place of `version`.
`ghul` fetches the head of the branch the first time a build needs it, and
builds use that commit until you run `ghul update` in the project's
directory.

With either `version` or `branch`, a `directory` names the library's
directory within the repository, so one repository can hold several
libraries.

### which version a build uses

If you write an exact version, such as `1.2.3`, every build on every machine
uses that release.

A range means that you don't mind which release in it a build uses. `ghul`
uses the highest release in the range that is already on the machine, so the
same project can use different releases on different machines. Projects share
the releases on a machine: when one project fetches a newer release, every
other project whose range includes that release uses it too. If you want
the same release everywhere, write an exact version.

A build uses the network only if the machine doesn't have a release in the
range. `ghul` then fetches the newest one, or reports the range and the
releases the machine has if it can't. The same applies to `ghul-llvm`, and to
the ghul-runtime that a dotnet build uses, which can be the one that comes
with the compiler.

Run `ghul update` in the project's directory to fetch the newest releases its
ranges include and the heads of its branches. `ghul update --check` lists
them without fetching anything. `ghul update` doesn't change the manifest. If
a library has a newer release outside its range, `ghul update` reports it, and
you can edit the range to use it.

If the ghul-runtime on the machine is older than one of the project's
libraries needs, and the project's own range includes a new enough release,
the build uses that one instead.

If the project's range doesn't include a new enough release, `ghul` stops:

```text
ghul-runtime: my-game needs 64.7.3, but ghul-raster 2.0.0 needs >=64.8.0; raise ghul-runtime in my-game, or use an older ghul-raster
```

To use an older release of a library that another library depends on, add it to
your project's own `dependencies` with the version you want.

If the project and its libraries declare the same library, or several of the
libraries do, the build uses one release for all of them. That release has to
be in every one of the ranges. For example, if your project has
`ghul-raster` at `1.4.0` and `ghul-gui` accepts `>=1.4.0`, the build uses
1.4.0, even if a newer release is on the machine. If all of the versions are
ranges, the build uses the highest release on the machine that is in every
range, and fetches the newest one if the machine doesn't have any.

If no version is in every range, `ghul` stops, and names two of the manifests
and the versions they need:

```text
ghul-raster: my-game needs 1.4.0, but ghul-gui needs >=1.5.0
```

To fix this, change the version in your project, or use a release of the
library that accepts it.

### dependencies of libraries

A library's own dependencies are compiled in too, each one before the
libraries that use it. A `path` in a library's manifest is relative to that
library's directory.

A wasm build needs `ghul.compiler` 64.15.0 or newer. If the newest compiler
installed is older, the build installs the newest release and uses that.

## overriding the manifest

Three options override the manifest for one build. A repository uses them to
test its own checkout, and a release uses them to stamp its version:

- `--version <version>` builds the program as that version, in place of the
  manifest's `version`.
- `--compiler <command>` builds with the command you give, such as
  `dotnet /path/to/publish/ghul.dll`, in place of an installed compiler. The
  build uses the same libraries as it does with an installed compiler.
- `--library <name>=<path>` compiles the source library `name` (such as
  `ghul-runtime`) from the directory at `path`. You can give it more than
  once.

All three options work with `build`, `run` and `ghul project response-file`,
and `--compiler` also works with `ghul project compiler`.

Two environment variables override the manifest for every build. A test
harness that drives `ghul` uses them to choose the compiler for all its
builds:

- `GHUL_COMPILER` is a compiler command, in the same form `--compiler`
  takes. It overrides `--compiler`.
- `GHUL_COMPILER_VERSION` is refused.

## compiler hosts

The compiler host is the way `ghul` runs the compiler. `ghul` chooses it
like this:

1. `--compiler-host`, on `ghul project compiler` and
   `ghul project response-file`.
2. Otherwise, `defaults.compiler-host` in the configuration file, which
   applies to every build and every editor:

   ```json
   { "defaults": { "compiler-host": "native" } }
   ```

3. Otherwise, on Linux x64 and arm64, where the native compiler is
   published, `ghul` uses that compiler, and falls back to the wasm-built
   compiler if it can't. Everywhere else, `ghul` uses the wasm-built compiler
   under Node.js. This is the same whichever way you installed `ghul`.

`ghul` uses the managed compiler, the one that runs on .NET, only when you
name it, and for builds for the dotnet target. If a machine used the managed
compiler before this choice changed, `ghul` fetches the compiler it now uses on the next build, and says
so.

The hosts are:

- `wasm`: the wasm-built compiler, run by Node.js. If the machine doesn't
  have a Node.js that can run it, `ghul` fetches one.
- `dotnet`: the managed compiler, run by the .NET host.
- `native`: the native compiler, an executable that the compiler builds from
  its own source, for Linux on x64 and arm64. It builds for wasm and native,
  and it serves an editor's analysis.

`ghul` installs each compiler when it is first needed, into its own
directory under the compiler cache, `compilers`. The native compiler's
directory is `compilers/llvm`.

Before ghul-cli 13, `native` named the Native AOT compiler, and `llvm` named
the compiler that is now `native`. You can no longer choose the Native AOT
compiler by name. If you name any other
host, or a host this machine can't have, `ghul` reports an error that names
the value.

When you give the compiler as a command, with `--compiler` or
`GHUL_COMPILER`, `ghul` runs that command as given, whatever the host
setting says. A manifest can't choose the host. `ghul` ignores
`GHUL_COMPILER_HOST` and prints a warning that names the option and the key
that replaced it.

## native executables

A project that lists the `native` target builds a native executable for Linux
on x64 or arm64 into `out/native/`, and `ghul run --target native` runs it
directly. With ghul.compiler 65.8.0 or newer, an x64 executable needs an
x86-64-v3 CPU (one with AVX2 and BMI2, from about 2013 on).

The first native build also fetches the newest release of `ghul-llvm`, the
linker and runtime that the build links with, into the same cache. Later
builds use the one on the machine, and `ghul update` fetches a newer one. To
use a different `ghul-llvm`, set `GHUL_LLVM` to its path.

The compiler's code generation for this target is at an early stage. When a
build uses something the compiler can't compile for native yet, the compiler
reports it.

### the old name, llvm

Before ghul-cli 13, the `native` target was called `llvm`. You can still use
the old names, but `ghul` prints a warning, once for each run, and a later
major version removes them:

| old name | new name |
| --- | --- |
| `"targets": ["llvm"]` | `"targets": ["native"]` |
| `"llvm": { ... }` | `"native": { ... }` |
| `llvm.native` | `native.system-libraries` |
| `--target llvm`, `GHUL_TARGET=llvm` | `--target native`, `GHUL_TARGET=native` |
| `--compiler-host llvm` | `--compiler-host native` |

A manifest can't have both an `llvm` and a `native` section, or list both
targets. The output directory follows the name in `targets`: a project that
lists `llvm` still builds into `out/llvm/`. When you change `targets` to
`native`, the build moves to `out/native/`, so change any command that names
the directory too.

The code generator is still called `llvm`, and so is the `ghul-llvm` tool,
which you still install with `ghul install llvm`.

### debugging

A native debug build has DWARF line tables and variables, and isn't
optimized unless you give `--optimise`. It needs ghul.compiler 65.14.0 or
newer. If the newest compiler installed is older, `ghul` installs the newest
release for the build. `objdump` shows the source beside the machine code,
and `gdb` steps through it:

```sh
ghul build --debug
objdump -d -S out/native-debug/<name>
gdb out/native-debug/<name>
```

### ghūl's own code generator

By default, LLVM generates the machine code of a native executable. The
compiler also has a code generator of its own, for x86-64 Linux. To use it for
one build, pass `--code-generator ghul` to `ghul build`, `ghul run` or
`ghul test`:

```sh
ghul run --code-generator ghul
```

To use it for every native build of a project, set it in the manifest:

```json
"native": { "code-generator": "ghul" }
```

`--code-generator llvm` overrides the manifest for one build.

The build goes into its own directory, such as `out/native-ghul/` or
`out/native-O3-ghul/`. LLVM still links the program.

If the generator can't compile some of your program's functions, the build
stops with an error that names each of them and the reason. To build that
program, use LLVM: set `code-generator` to `llvm` in the manifest, or pass
`--code-generator llvm` for one build.

`ghul` reports an error, and doesn't build with LLVM instead, if:

- the machine isn't x86-64 Linux
- the project is a library or an object, although `ghul test
  --code-generator ghul` can test a library
- you pass `--emit`, because it lists the code LLVM generates
- the compiler is too old to have the generator, or too old to use it for a
  dynamically linked program

Backtraces and debuggers can't show line numbers for the code that this
generator compiles. That includes a `--debug` build.

### reading the generated code

`ghul build --emit asm` writes the assembly the native target generates, for
you to read rather than to assemble. `--emit ll` writes the LLVM IR,
optimized at the build's level.

Each listing goes into its own directory beside the program's. The
directory has the name of the build's directory with `-asm` or `-ll` added:
`out/native-asm/<name>.s`, `out/native-O3-ll/<name>.ll`,
`out/native-debug-asm/<name>.s`. `--optimise` and `--debug` work as they do
for a program. At the default level, 2, the listing shows the same code
`ghul build` would link.

`--emit` doesn't build a program, so `ghul run` and `ghul test` refuse it,
and so does a build for any target other than native. The listing covers the
whole module, including the runtime library's code, not only the project's
own functions.

```sh
ghul build --emit asm
less out/native-asm/<name>.s
```

## builds for .NET

A project that lists the `dotnet` target builds a .NET program into
`out/dotnet/<name>.exe`, and `ghul run --target dotnet` runs it with
`dotnet`.

The build doesn't use a .NET project file or MSBuild. Instead, `ghul` gives
the compiler two things:

- the .NET base library's reference assemblies, found the same way the
  compiler finds them: the SDK's reference pack, or the runtime's own
  assemblies where only the runtime is installed
- the `ghul-runtime` assembly

Only the compiler that runs on .NET can write .NET assemblies, so a dotnet
build always uses that compiler, whatever compiler host you configure for the
other targets.

On .NET, the runtime stays a separate assembly instead of being compiled into
the program. A dotnet build references the `ghul.runtime` package at the
release that the manifest's `ghul-runtime` dependency resolves to. `ghul`
looks for the package in these places, in order:

1. the NuGet packages folder, if a .NET build has already restored the
   package there
2. `~/.cache/ghul-cli/runtimes/<version>/`, downloading it there if it isn't
   already present. `GHUL_RUNTIME_FEED` names a different feed to download
   from.

`ghul` uses the compiler's own runtime instead when that runtime is the same
release, and when the dependency names a branch or a directory rather than a
release.

`ghul` copies the runtime assembly beside the program, along with the
`.runtimeconfig.json` the compiler writes. The compiler compiles in the other
ghūl libraries the manifest names from source, as it does on the other
targets, and each of those libraries must list `dotnet` among its targets. A
library project builds to `out/dotnet/<name>.dll`.

A dotnet build doesn't reference anything else. `ghul` refuses a manifest
that asks for a NuGet package, a project reference or a framework reference
such as ASP.NET, whether under `dotnet.packages`, under `dotnet.frameworks`,
or as a dependency that names a `nuget` package. Build those programs with
the .NET SDK, from a `.ghulproj` and `dotnet build`.

```sh
ghul new hello --target dotnet
cd hello && ghul run
```
