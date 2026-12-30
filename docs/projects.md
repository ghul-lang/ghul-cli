# projects

A directory that holds a `ghul-project.json` file is a project. The file is
the project's manifest. It gives the project's name, says whether the
project is a program, a library or an object for a C program, and lists the
targets it builds for and where its sources are:

```json
{
    "name": "greeter",
    "kind": "program",
    "version": "0.1.0",
    "targets": ["wasm", "native"],
    "sources": ["src/**/*.ghul"],
    "requires": { "compiler": ">=71.12.0" },
    "dependencies": { "ghul-runtime": { "version": ">=38.12.0" } },
    "language": { "underscore-access": "private", "default-use": ["Collections"] },
    "diagnostics": { "suppress": ["redundant-semicolon"], "warn-as-error": ["cast-may-throw"] },
    "wasm": { "engine": "node" },
    "native": { "optimise": 3, "requires": { "ghul-llvm": ">=1.9.0" } }
}
```

## manifest keys

Only `name` is required. The other keys are:

- `version`: the version the program is built as. The program can read it
  as `Ghul.ENVIRONMENT.program_version`. A build passes it to the compiler
  as `--version`, and `--version <version>` on the command line overrides
  it.
- `kind`: `program`, the default, `library`, or `object`, an object file that
  a C program links, as described in [objects for C](#objects-for-c).
- `targets`: the targets the project can be built for, from `wasm`, `native`
  and `dotnet`, with the most preferred first. Unless you give `--target`,
  `ghul new` writes `["native", "wasm"]` on Linux x64 and arm64, where
  ghul-llvm is released, and `["wasm", "native"]` everywhere else. A build
  uses the first target in the list that the machine can build. So by
  default a project builds natively on Linux and for wasm elsewhere, unless
  `--target` names the other one. `dotnet` builds only on a machine that has
  .NET.
- `requires`: the oldest compiler release the project works with, as a
  range. `ghul new` writes a floor (`>=`) for the release that was in use
  when it ran. `ghul` uses the newest compiler on the machine, so a floor
  never holds a newer compiler back. Instead, on a machine whose compiler is
  older than the floor, `ghul` updates the compiler. If the range doesn't
  include the newest release, `ghul` reports it. If you name a compiler below
  the floor with `--compiler` or `GHUL_COMPILER`, `ghul` uses it and prints a
  warning. If there is no `requires`, any release will do.
  `ghul` also checks the `requires` of each library that the project depends
  on. If a library doesn't accept the compiler, the build stops, and the
  message names the library, the compiler in use and the versions that the
  library accepts. `ghul` doesn't update the compiler for a library, so run
  `ghul update`. If you name a compiler with `--compiler` or
  `GHUL_COMPILER`, `ghul` prints the message as a warning and builds.
- `dependencies`: the libraries the project compiles in, as described in
  [the wasm target](targets.md#the-wasm-target).
- `language`: the options that change what the program means:
  `underscore-access`, `global-namespace`, `default-use`, `define` and
  `reflection`. `reflection` says which types a wasm or native build describes
  for reflection:
  - `none`, the default
  - `roots`: the types marked `@reflected()`, and the types their
    descriptions reach
  - `all`

  `reflection` doesn't affect a dotnet build, because the .NET runtime
  describes every type.
- `diagnostics`: the options that change only what the compiler reports:
  `suppress`, `warn-as-error`, `warn` and `warn-as-hint`. Each is a list of
  diagnostic names.
- `compiler-options`, `wasm.compiler-options`, `native.compiler-options` and
  `dotnet.compiler-options`: lists of arguments that `ghul` passes to the
  compiler as written. Use them for a compiler option that ghul-cli doesn't
  have a key for, such as an experimental one.
  - `ghul` passes them after the options above: first `compiler-options`, on
    every build, then the target's own list, on that target's builds. So
    `"compiler-options": ["--union-variance"]` turns that option on for every
    target.
  - Builds, tests, runs and the editor all get these options.
  - The compiler reports any option it doesn't know.
  - `ghul` refuses `-o`, `--output`, `--target`, `--library`, `--object`,
    `--library-source`, `-A`, `--analyse`, `-a`, `--assembly`, `--reference`
    and `--exclude-runtime-symbols`, because ghul-cli sets them itself.
  - Only the project being built passes its lists. `ghul` doesn't read a
    library's lists, because the library's sources compile inside the
    project's build.
- `dotnet.invariant-globalization`: when this is `true`, a dotnet program
  runs with invariant globalization, so culture-sensitive formatting and
  comparison behave the same on every machine. The default is `false`.
- `pre-build` and `post-build`: commands that run before and after the
  project is built, as described in
  [build commands](#build-commands).
- `runs`: the program that `ghul run` and `ghul test` run for an `object`
  project, as described in [objects for C](#objects-for-c).
- `built-by`: the command that builds the project, if `ghul` can't build it,
  as described in [projects that `ghul` can't build](#projects-that-ghul-cant-build).
- `shell`: the functions that call the program from ghūl OS's shell, as
  described in [functions for a shell](#functions-for-a-shell).
- `wasm`, `native` and `dotnet`: settings that only that target reads.
  `native` was called `llvm` before ghul-cli 13, and `ghul` still accepts
  [the old name](targets.md#the-old-name-llvm).
  - `wasm.engine` chooses what runs the module (see
    [engines and global defaults](targets.md)).
  - `native.optimise` is the default optimization level.
  - `native.requires` names the oldest `ghul-llvm` release the project works
    with, as `requires` does for the compiler. `ghul new` writes it for a
    project that builds for native.
    `ghul` checks it for each library that the project depends on as well,
    and stops the build if a library doesn't accept the `ghul-llvm` in use.
  - `native.code-generator` is `llvm`, the default, or `ghul`, which is only
    for programs on x86-64 Linux (see
    [ghūl's own code generator](targets.md#ghūls-own-code-generator)).
  - `native.collector` is `default`, `parallel` or `ghul`. The `parallel`
    collector marks with several threads, which helps a program that keeps a
    large heap. It costs a small program memory and speed, so it isn't the
    default. The `ghul` collector is written in ghūl, and is experimental. Only
    a statically linked program that LLVM generates code for can use it, and
    the program can't start a thread. See
    [its other limits](https://github.com/ghul-lang/ghul/blob/main/docs/targets.md#the-collector-written-in-ghūl).
- `native.link`, `native.libraries` and `native.library-paths`: native code that a
  native program links with.
  - `link` lists object files and static archives. `ghul` passes each one to
    the compiler as `--native-input`.
  - `libraries` lists library names, linked as `lib<name>.a`. `ghul` passes
    each one as `--native-library`.
  - `library-paths` lists the directories to search for them. `ghul` passes
    each one as `--native-library-path`.
- `native.link-mode`: `static`, the default, or `dynamic`. A program linked
  statically runs on any Linux of its architecture. A program linked
  dynamically is linked against the system's glibc and shared libraries, and
  needs them on the machine where it runs. Only a program sets `link-mode`,
  because a library isn't linked.
- `native.system-libraries`: the system libraries the project needs, such as
  zlib or SQLite, each under a name of its
  own. When `ghul` builds a program that uses the project, it checks these
  libraries and links them. This lets a library project bring its
  system dependency with it:

  ```json
  "native": {
      "system-libraries": {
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

  - `soname` is required. It names the shared library that a dynamically
    linked program is built against. The dynamic loader checks it again when
    the program starts.
  - `libraries` are the names to link, as `lib<name>`. The first one is the
    library the soname names. By default, `libraries` is the key itself.
  - `version` is a range of the library's releases. `ghul` checks it like
    this:
    1. If pkg-config is installed and knows the package, `ghul` checks the
       version pkg-config gives. `pkg-config` names the package; by default
       it is the key.
    2. Otherwise, if `file-version` is `true`, `ghul` checks the version in
       the shared library's file name. Use this when the file name carries
       the release, as zlib's does (`libz.so.1.3.1`).
    3. Otherwise, `ghul` doesn't check the version.
  - `install` lists, for each distribution, what to install. `ghul` puts it
    in the message it prints when the library is missing.

  In a dynamic link, `ghul` finds each library the way
  `ghul-llvm --find-library` does: where the dynamic loader looks, or in
  `native.library-paths`, through the runtime file its soname names. So the
  library's runtime package is enough (`zlib1g`, not `zlib1g-dev`).

  In a static link, each library must be a static archive built for musl,
  either named in `native.link` or found in `native.library-paths`. `ghul`
  refuses glibc's own archives. For either problem, the message tells you to
  link dynamically instead.

  If more than one project declares a library, `ghul` links it once, and the
  version must fall in every declarer's range.
- `test`: what `ghul test` adds to the project. Nothing else reads this
  section.
  - `sources`: the globs that name the test sources.
  - `dependencies`: the libraries the tests need beyond the project's own,
    written the same way as `dependencies`.
  - `snapshots`: a directory inside the project that holds the program's
    snapshot cases.

  The section needs `sources`, `snapshots` or both. `ghul` doesn't assume
  anything: a project without a `test` section has no tests, and
  `ghul test` tells you what to add. `ghul new` writes a `test` section
  that names `tests/**/*.ghul` and the newest release of ghul-testing, and a
  first test in `tests/example_tests.ghul`.
- `wasm.externs`: a JavaScript module whose exported functions supply the
  program's `@extern` functions on wasm. A build copies the module beside the
  output and writes `<program>.externs.mjs` there to re-export it. The loader
  imports that file when the program runs. If two modules export the same
  function, `ghul` reports an error that names both.

Paths in `native` and `wasm` are relative to the manifest's directory. A
dependency's own `native.link`, `native.libraries`, `native.library-paths`,
`native.system-libraries` and `wasm.externs` apply to every program that compiles the
dependency in. Their paths stay relative to the dependency's own root.

If the manifest has a key `ghul` doesn't know, `ghul` reports an error; it
never ignores the key. `ghul` refuses the keys of the first version of the
manifest, `tools`, `options`, `prefer`, `engine`, `host` and
`compiler-build`, with a message naming what replaced each one.

## building and running

`ghul build` builds the project in the current directory into
`out/<target>/`. `ghul run` builds the project and then runs it, passing the
arguments after `--` to the program. `ghul run <script>` still runs a script,
whether or not you are in a project.

If you run a project again and nothing has changed, `ghul run` and `ghul test`
don't build it again. They build it again after you change, add or delete a
source file or change the manifest, and after `ghul update` brings in a newer
compiler, library or `ghul-llvm` that the project uses. To build it again
yourself, run `ghul build`.

A project that lists one target builds for that target. When a project lists
several, `ghul` chooses the target like this:

1. If you give `--target`, `ghul` builds for that target.
2. Otherwise, if `GHUL_TARGET` is set in the environment, `ghul` builds for
   that target.
3. Otherwise, `ghul` builds for the first target in `targets` that the
   machine can build and run with what is already installed. If it can't
   build and run any of them that way, it builds for the first target it can
   build. native needs ghul-llvm, which only supports Linux on x64 and arm64 and
   is fetched by the first build. wasm can always be built; running it needs
   Node.js, which a run fetches when it isn't installed. So a project that
   also lists a target the machine can already build and run builds for that
   target instead of fetching Node.js.

When `ghul` passes over a target it can't build at all, it prints one line
saying which target it built for instead. Otherwise it doesn't print
anything about the choice. If it can't build any listed target, it says why
for each one and doesn't build anything.

A script doesn't have a manifest. `ghul` builds a script for native where
ghul-llvm is released and for wasm elsewhere, unless `GHUL_TARGET` names a
target.

## testing

`ghul test` builds the project with its `test` section's sources and
libraries added, as a separate program in `out/<target>/<name>-tests`, and
runs it. `ghul test` builds for wasm and native.

The test build describes the program's types for reflection, as
`"reflection": "roots"` does, unless the manifest asks for `all`. The test
program has its own entry. That entry uses ghul-testing's `Testing.DISCOVERY`
to find every method and global function marked `@test()` in the project's
own sources, and runs them with `Testing.RUNNER`. The project's own entry and
top-level statements are compiled but not run.

The runner writes TAP version 14 to standard output. `ghul test` exits with
the runner's status:

- 0 when every test passed
- 1 when any test failed
- 2 when the runner didn't understand an argument, or no test was selected

`ghul test` passes the arguments after `--` to the runner: `--filter
<pattern>`, `--shard <i>/<n>`, `--list` and `--format text`.

While `ghul test` runs, it publishes its progress in the same place ghul-test
publishes its own: `$XDG_RUNTIME_DIR/ghul-test/<pid>.json` and
`<pid>.events`. Set `GHUL_TEST_NO_PROGRESS` to turn this off.

### snapshot cases

If the `test` section has `snapshots`, `ghul test` also builds the program
itself, as `ghul build` does. It then runs the program once for each
snapshot case. A snapshot case is a directory directly inside the snapshots
directory that holds one or more of the files below. `ghul test` runs the
cases in name order. The files are the same ones ghul-test uses:

- `run.expected`: what the program prints on standard output.
  `run.wasm.expected` or `run.native.expected` replaces it on that target. You
  can also name the native file `run.llvm.expected`.
- `run.err.expected`: what the program prints on standard error. `ghul test`
  checks standard error only when this file exists.
- `run.exit.expected`: the program's exit status. Without this file, the
  expected status is 0.
- `run.in`: the program's standard input.
- `run.args`: the program's arguments, one on each line.
- `ignore-space`: when this file exists, `ghul test` treats each run of
  spaces and tabs as one space and drops trailing spaces before comparing.
  `ghul test` never compares carriage returns.
- `fixture/`: `ghul test` copies this directory to a scratch directory and
  runs the program there. Without it, the program runs in the project's
  directory.

`ghul test` skips a case that has `run.session` or `run.check`, because
those are for ghul-test to run. It doesn't compare `*.png.expected` images.

`ghul test` reports each case as a TAP test, in a report of its own after
the unit tests' report. It keeps what the program printed in
`out/<target>/snapshots/<case>/`, so you can read it after a failure. The
exit status is the higher of the unit tests' status and the snapshot cases'
status. If the program doesn't finish within five minutes, `ghul test` stops
it and the case fails.

`ghul test --capture` writes each case's expected files from what the
program does now, instead of comparing. It doesn't run the unit tests. If
the snapshots directory doesn't have any cases yet, `ghul test --capture`
creates one named `default`. So to add a project's first snapshot, add the
`snapshots` key and run `ghul test --capture`:

```json
"test": { "sources": ["tests/**/*.ghul"], "snapshots": "tests/snapshots" }
```

## build commands

Building a project runs the commands in its manifest. If you didn't write the
project, read its `pre-build` and `post-build` before you build it.

```json
"pre-build": [["cc", "-c", "query.c"]],
"post-build": [["cp", "out/native/greeter", "dist/greeter"]]
```

Each is a list of commands, and each command is a list that holds a program
and its arguments. `ghul` starts the program directly, without a shell, so
pipes, wildcards and variables don't work in a command. To use those, put them
in a script and name the script as the program.

- `ghul build`, `ghul run` and `ghul test` run the `pre-build` commands first,
  in order, before they look for the project's sources. So a command can write
  a source file.
- The `post-build` commands run after the project is built successfully.
  They don't run for `ghul build --emit`, or for the program that
  `ghul test` builds from the project's `test.sources`.
- Commands run in the project's directory. A program written as a relative
  path, such as `./generate.sh`, is found there. Otherwise, it is found on
  the `PATH`.
- `ghul` prints each command before running it. What a command writes to
  standard output goes to standard error.
- If a command fails, the build stops and `ghul` exits with status 1.
- `ghul run` always rebuilds a project that has commands, because `ghul`
  doesn't know which files the commands read.

`ghul` runs only the commands of the project you are building. It doesn't run a
library's commands, and a collection's `defaults` can't have any. An editor
that opens the project doesn't run them either.

## projects that `ghul` can't build

Some projects need a build that `ghul build` doesn't do. An operating system's
kernel is one, because it links with a layout of its own. You can still give
such a project a manifest, so that an editor can analyze its source. Set
`built-by` to the command that builds it:

```json
{
    "name": "kernel",
    "kind": "library",
    "targets": ["native"],
    "built-by": "./build.sh"
}
```

`ghul build` and `ghul run` then stop with an error that names the command:

```
ghul: kernel: ghul can't build this project: run ./build.sh
```

`ghul` doesn't run the command itself. `ghul test` builds and runs the project's
[test sources](#testing) if the manifest lists any, and otherwise stops with the same
error. `ghul update` still updates the project's libraries, editors still analyze
the project, and other projects can still use it as a library.

Versions of `ghul` before 13.5 report `built-by` as an unknown key.

## functions for a shell

In the shell of [ghūl OS](https://github.com/ghul-lang/ghul-os), you type lines
of ghūl. A program's `shell` section describes the functions that call the
program from there:

```json
{
    "name": "clock",
    "shell": {
        "opens": "window",
        "functions": [
            { "name": "clock", "description": "shows the time" },
            {
                "name": "clock",
                "description": "shows the time in another time zone",
                "parameters": [
                    { "name": "hours", "type": "double", "description": "hours ahead of UTC" }
                ],
                "arguments": ["--offset", "{hours}"]
            }
        ]
    }
}
```

- `opens` is `console`, the default, `window` or `terminal`:
  - `console`: the shell waits for the program, which uses the shell's console.
  - `window`: the program opens its own window, and the shell doesn't wait.
  - `terminal`: the program runs in a new terminal window, or in the shell's
    console if there isn't a screen.
- `functions` lists the functions. Two functions can have the same name if
  their parameters have different types.
- `name` has lowercase letters, digits and `_`, and starts with a letter.
- `description` is optional, for a function or for a parameter.
- `parameters` lists the parameters. Each one has a `name` and a `type`:

| `type` | In a call | The program's argument |
| --- | --- | --- |
| `string` | `string` | the same text |
| `int`, `long`, `double` | the same type | the number |
| `bool` | `bool` | `true` or `false` |
| `file`, `directory` | `string` | a path |
| `strings` | `string[]` | one argument for each string |

- Only the last parameter can be `strings`.
- Only one parameter can be a `file` or a `directory`. The program can read that
  directory, or the directory that the file is in. To let the program change
  what is there, add `"access": "write"` to the parameter.
- `arguments` lists the arguments that the program gets. `{hours}` stands for the
  parameter `hours`. For a brace itself, write `{{` or `}}`. If you leave
  `arguments` out, the program gets the parameters in order.
- `returns` is for a program that writes values for the shell, rather than text.
  `{ "each": "Commands.Match" }` is for a sequence of values of that type, and
  `{ "one": "int" }` is for a single value.
- `takes` is for a program that reads a sequence of values, as in
  `{ "each": "People.Name" }`. `ghul` doesn't check that the type exists.

`ghul` only checks this section. It doesn't change how `ghul` builds or runs the
program. Only a program can have a `shell` section, and a collection's `defaults`
can't.

Versions of `ghul` before 13.14 report `shell` as an unknown key, and those before
13.16 report `returns` and `takes`.

## objects for C

A project whose `kind` is `object` builds one object file that a C or C++
program links. The C program calls the functions that the project marks with
`@export`:

```json
{
    "name": "query",
    "kind": "object",
    "requires": { "compiler": ">=96.11.0" },
    "dependencies": { "ghul-runtime": { "version": ">=63.11.0" } }
}
```

```ghul
use Ghul.Pipes

@export()
sum_of_squares(count: int) -> int => 1::count |> map(n => n * n) |> sum()
```

`ghul build` writes `out/native/query.o` and the C header `out/native/query.h`,
which declares each function:

```sh
ghul build
cc -Iout/native main.c out/native/query.o -lm
```

The object holds the ghūl runtime, so the C program doesn't need any other
file. An object builds only for the `native` target, which is its default, and it
links against the system's C library, so you can't set `native.link-mode`.

To link the C program as part of the build, name the command in `post-build`.
To run that program with `ghul run`, and check it with `ghul test`, name it in
`runs`:

```json
"post-build": [["cc", "-Iout/native", "main.c", "out/native/query.o", "-lm", "-o", "out/native/query"]],
"runs": "out/native/query"
```

The path in `runs` is relative to the project's directory, and must be inside
it. If `post-build` doesn't write the program, the build fails. Without `runs`,
`ghul run` reports an error, because an object can't be run. With `--debug`, or
another `--optimise` level, `ghul` writes the object to a directory of its own,
such as `out/native-debug`, so a command that names `out/native/query.o` doesn't
link it.

If the project or a library it uses names libraries in `native.system-libraries` or
`native.libraries`, pass those to `cc` too. The comment at the top of the header
lists them. The [compiler's documentation](https://github.com/ghul-lang/ghul/blob/main/docs/targets.md#functions-c-calls)
describes `@export`, and the limits on linking an object.

## workspaces and collections

Two other kinds of manifest describe a directory that doesn't own any
sources and doesn't build anything. `ghul build` and `ghul run` refuse them,
and name the kind.

A `workspace` lists the projects under it in `members`, as paths or globs
relative to its own directory. An editor that opens the directory can then
start one analyzer for each project:

```json
{
    "kind": "workspace",
    "members": ["cli", "project", "tools/*"]
}
```

A `collection` holds projects that are independent programs rather than
parts of one program, such as a directory of examples or test cases:

```json
{
    "kind": "collection"
}
```

Neither kind has `targets`, `sources` or `dependencies` of its own, and
`name` is optional. An editor doesn't analyze the contents of a collection
as one project. A project inside the directory of any other manifest belongs
to the nearest manifest above it.

## settings shared by a collection

A collection's `defaults` holds settings that every project under it takes,
so you write them once instead of in each project:

```json
{
    "kind": "collection",
    "defaults": {
        "targets": ["native", "wasm"],
        "sources": ["*.ghul"],
        "dependencies": { "ghul-runtime": { "version": ">=61.0.1" } },
        "diagnostics": { "warn-as-error": ["null-deref"] }
    }
}
```

`defaults` takes any key a project's manifest takes, except `name`, `kind`,
`version`, `members`, `inherit`, `pre-build`, `post-build`, `runs`,
`built-by` and `shell`, which each project writes for itself. If
a project under the collection doesn't give a `name`, `ghul` names it after
its folder, so the project's manifest can be just `{}`. The project still
needs that manifest: the manifest is what makes the folder a project.

`ghul` looks for the collection by checking each directory above the
project's own, nearest first:

- If the directory holds a `ghul-project.json`, the search stops there. If
  that manifest is a collection, the project takes its defaults. If it is any
  other kind, the project doesn't take any defaults.
- If the directory holds `.git`, it is the root of the repository, and the
  search doesn't go above it. The search also doesn't go above the
  project's own directory when that holds `.git`, or above the root of the
  file system. In those cases the project doesn't take any defaults.

So only one collection applies. A collection nested inside another replaces
the outer one instead of adding to it.

The project's own settings win over the collection's:

- An object, such as `dependencies` or `diagnostics`, merges key by key, so
  a project can change one dependency and keep the others.
- Any other value, including a list, replaces the inherited value
  completely. A project that writes `suppress` needs to write the whole
  list.
- `null` removes an inherited key: `"dependencies": { "ghul-raster": null }`.
- `"inherit": false` takes nothing from the collection.

Paths in the defaults, such as a dependency's `path`, are relative to the
collection's directory. `sources` globs are relative to each project's
directory. When an inherited setting has a problem, `ghul` reports it
against the collection's file, as `defaults.<key>`. `ghul project show`
prints a project's manifest with the defaults applied, as a build reads it.

`ghul` reads a dependency's manifest exactly as it is written: a library
doesn't take any defaults from the project that uses it.

## Rosetta Code solutions

`ghul rosetta <task>` fetches a solution from
[ghul-rosetta-code](https://github.com/ghul-lang/ghul-rosetta-code) into a
project. You name the task by its slug, as it appears in the repository's
`tasks/` directory and in its address on ghul.dev, such as `100-doors`.
`ghul rosetta` puts the project in a directory with the task's name, or in the
directory you give after it.

Some tasks are solved in more than one way. To fetch one of the solutions, also
name the part: `accumulator-factory/02-generic-over-any-number`. If you name
only the task, `ghul rosetta` fetches every part, each into a project of its
own. The task's directory is then a [collection](#workspaces-and-collections)
that holds those projects.

The repository's index says what the solution needs. `ghul rosetta` fetches
everything at the commit the index was made from: the solution's sources into
`src/`, and any file the solution reads beside the manifest, because the
program runs from there. The manifest lists the targets the solution passes
its tests on: `native` if it builds and passes as a native executable, and `wasm` if it
runs as WebAssembly.

A few solutions build only for .NET. `ghul rosetta` doesn't fetch those. It
prints the address of the source on GitHub, and exits with status 1 if there
isn't another part to fetch. If a solution has [build commands](#build-commands),
`ghul rosetta` prints the ones that building the project will run. It doesn't
run them itself.

`ghul rosetta` also fetches the files the repository tests the solution
with, into the snapshot case `tests/snapshots/default/`, and the manifest's
`test` section names that directory. So `ghul test` checks the program
against what the repository expects of it. If the index gives the diagnostic
options the repository builds the solution with, the manifest has them too. It
also has any other libraries the solution uses, and any `native` settings the
solution needs.

```sh
ghul rosetta 100-doors
cd 100-doors
ghul run --target native
ghul test --target wasm
```
