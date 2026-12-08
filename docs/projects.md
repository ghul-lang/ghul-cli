# projects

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
  `--analyze`, `-a`, `--assembly`, `--reference` and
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

## workspaces and collections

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
is optional. An editor does not analyze the contents of a collection as one
project, and a project nested inside any other manifest's directory belongs to
the nearest manifest above it.

## settings shared by a collection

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

## Rosetta Code solutions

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
