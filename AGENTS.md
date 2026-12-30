# AGENTS.md

Guidance for AI agents working in this repository.

## What this is

A global .NET tool for the ghūl language, written in ghūl, that runs a
`.ghul` file directly — including via a `#!/usr/bin/env ghul` shebang line
on Linux. See `.github/claude-review.md` for the fuller design summary.

## Layout

Each package is a folder of its own - `cli/`, `repl/`, `host/`,
`jupyter/`, `project/` - beside `unit-tests/` and `tests/`, with what they share
(README, LICENSE, VERSION, `Directory.*.props`, the tool manifest) at the
root. `ghul-cli.slnx` lists every project, so `dotnet build` at the root
builds them all, and `ghul-cli.code-workspace` opens each folder in VS Code.
Every package is packed into the root `nupkg/`, where the release job
looks for them.

- `editor-support/` — the native source library `ghul-editor-support`: the
  lexer, the color palettes, and the requests and replies of the compiler's
  analysis mode, for the REPL and for ghul-edit. It depends only on
  ghul-runtime, and its manifest covers its folder alone, so it can move to a
  repository of its own. For .NET its files are compiled into `ghul.repl.host`,
  `ghul.cli` and `ghul.repl`: each `.ghulproj` names the ones it takes.

- `cli/src/main.ghul` — the whole tool, packed as `ghul.cli` by
  `cli/ghul-cli.ghulproj`. Strips a leading `--no-cache`, then
  dispatches on the next argument: `--` skips straight to the default
  (unforced) run so a file literally named `run`/`compile`/`cache`/
  `install-compiler`/`version` can still be reached; otherwise a verb
  (`run`, `compile`, `install-compiler`, `cache`, `version`) or, with none
  of those, the argument is treated as a script to run only if it looks
  runnable — ends in `.ghul`, or is executable and starts with `#!` —
  refusing anything else unless `run` is given explicitly. `resolve_source`
  turns a script reference (a real path, or the `-` stdin marker) into the
  bytes that key its cache entry and a `materialize` function that hands
  the compiler a real `.ghul` path — reading stdin, or copying an
  extensionless file's content into one, since `ghul.compiler`'s own
  argument parser only recognises the `.ghul` extension (see the
  `resolve_source__materializes_a_dot_ghul_file_for_an_extensionless_script`
  unit test for why this needs a real regression test, not just a
  same-content smoke test). Finds its compiler through
  `Ghul.Repl.Host.COMPILER_STORE` and installs into it
  on first use (or on-demand for a specific version via `install-compiler`),
  choosing the one the machine can actually run, as `COMPILER_PLAN.order`
  decides: `COMPILER_DOWNLOAD`, which fetches the package straight from
  the NuGet flat-container feed - no `dotnet tool` call, so a machine with
  only the .NET runtime works - where there is a .NET host, and where there
  is none, since a managed compiler cannot be started without one, the
  llvm-built compiler where the release carries one for the platform
  (`NATIVE_COMPILER_DOWNLOAD`, Linux on x64 and arm64) and the wasm-built
  one under Node elsewhere. `COMPILER_RELEASES` finds the newest version: of a managed
  compiler in the NuGet index, and of the others in the GitHub releases
  their archives come from (`Ghul.Project.RELEASES`), which takes no API
  call unless the latest release lacks this platform's archive.
  `GHUL_COMPILER_FEED` names another feed, which then gives the version of
  every kind, and `GHUL_COMPILER_AOT_BASE` another release base.
  Computes a cache key from the
  script's bytes, its target and the cache format, compiles into
  `~/.cache/ghul-cli/scripts/<key>` when that cache entry doesn't already
  exist (or unconditionally under `--no-cache`), and runs the result. Both
  the install and the compile-into-a-cache-entry steps take a file lock
  (`acquire_lock`) so concurrent invocations serialise on the same work
  instead of racing; the compile path additionally builds into a
  uniquely-named scratch directory and renames it onto the real cache
  entry, so a reader's existence check never sees a half-written one and a
  losing racer just discards its redundant copy. `ghul cache clear` deletes
  the whole `ghul-cli` cache - compiled scripts, the libraries a wasm
  build fetched, and the compilers - and says where it was; `ghul version`
  reports the tool's own
  `AssemblyInformationalVersion` (the same reflection idiom `ghul`'s own
  `--version` uses in `ghul/src/driver/main.ghul`) alongside the highest
  `ghul.compiler` version held, if any.
- `repl/` — the `ghul.repl` package: the session core, published so that
  the browser playground and a notebook kernel build on the same one.
  `SESSION` holds the accepted cells and generates each submission's
  import prelude: `use default` unless made with `SESSION(false)`, one
  `use` per visible name naming the cell that last defined it, and the
  `use` directives earlier cells opened with, found by `USE_DIRECTIVES`
  from the text. It keeps one import per bound name, newest winning,
  since two imports of one name are a duplicate even when they name
  different things, and leaves out any the cell writes itself so the
  user's own line is the one compiled; `prelude_line_count` is per cell
  as a result. `accept` shows diagnostics as `DIAGNOSTIC_LINES.for_display`
  maps them: a cell is named `cell-<N>` and its lines counted past the
  prelude of the cell a location points into, which is why the session
  keeps each cell's prelude length. It compiles nothing, loads nothing, runs nothing and names
  no file: a host calls `prepare(source)` for the request, compiles that
  however it likes, and calls `accept(request, reply)` with what came
  back. `CELL_EXPORTS.read` takes an assembly the host has already
  loaded, so a host holding its cells as bytes never writes them out, and
  `CELL_ENTRY.run` invokes one. `CELL_DISPLAY` renders the value a cell
  ended on and prints nothing, so a terminal and a page show the same
  value the same way; a notebook wanting a MIME bundle replaces it.
  Where a host does write a cell out it
  names the assembly `<request.name>.dll`, since the compiler records a
  reference under the referenced file's own name.
- `host/` — the `ghul.repl.host` package: hosting a session in this
  process with an installed compiler, shared with the Jupyter kernel.
  `COMPILER_STORE` owns where compilers are held
  (`$XDG_CACHE_HOME/ghul-cli/compilers/<host>/<version>/`,
  `~/.cache/ghul-cli/compilers` where that is unset, `<host>` one of `dotnet`,
  `native`, `wasm` and `llvm`, several versions at once, highest winning where a
  build names none). Nothing is installed: a manifest names the version a
  project wants and the store makes it available, so a store sits in the
  cache beside the compiled-script and library caches rather than in
  `~/.local/share` - everything in it is re-fetchable and `ghul cache
  clear` takes the lot. A version there is either managed - `dotnet` and
  its own `ghul.dll` - or the statically linked
  `ghul-compiler` a Native AOT release ships, run with no assembly and no
  .NET beside it, and the store reads either the same way.
  `COMPILER_DOWNLOAD` installs a managed one from
  the NuGet flat-container feed with no `dotnet tool` call
  (`GHUL_COMPILER_FEED` names another feed) and `NATIVE_COMPILER_DOWNLOAD`
  installs the AOT one from the `ghul.compiler` release that carries it
  (`GHUL_COMPILER_AOT_BASE` names another base), which is what a machine
  with no .NET uses; both unpack into a scratch directory and rename onto
  the version's directory only once complete, under the store's install
  lock. `COMPILER_COMMAND` is
  how one is run, threaded through
  everything that starts the compiler. `HOST` asks the machine what it
  can run - the runtime identifier a release names its archives by, the
  .NET host on DOTNET_ROOT or PATH, and node - rather than taking any of
  it from configuration. `REFERENCE_ASSEMBLIES` (which delegates to the
  project package's) finds the
  reference assemblies to point the compiler at where the machine has no
  SDK ref pack, so a script compiles with only the .NET runtime
  installed. `HOST_SESSIONS.start` assembles one. `SERVER_BACKEND` compiles on one
  `ghul-compiler --compile-server` started with the session, falling back to
  `SPAWN_BACKEND` (the compiler per cell, about a second each) for good
  when the server fails. The server also answers completeness checks
  once it is ready, which `HOSTED_SESSION.check` asks before falling back
  to `COMPLETENESS_CHECK`;
  `CELL_RUNNER` runs each cell on a background thread of its own so
  `HOSTED_SESSION.interrupt()` (any thread) can stop waiting for it, and
  `DETACHED_START` starts the long-lived compiler and analyser under
  `setsid` so the terminal's Ctrl-C does not reach them.
  `SESSION_LOAD_CONTEXT` resolves the cells' own ghūl runtime, which is
  not the one this tool was built against; `HOSTED_SESSION` is the three
  steps in order, running an accepted cell after it has joined the
  session, and writes nothing to the console. `ANALYSIS_SESSION`
  answers completion, hover and diagnostics for text not yet submitted from one
  `ghul-compiler --analyse` per session, started on first use: the text is
  analysed as `input.ghul` after the prelude it would be compiled with,
  positions move past the prelude and back, and each accepted cell reaches
  the analyser through the `add_references` request before its next
  question. `COMPLETENESS_CHECK` runs
  `ghul-compiler --check-complete` (a spawn per call, a few hundred
  milliseconds) and answers complete, incomplete or invalid.
- `cli/src/repl/` — the terminal front end. At a terminal `CELL_EDITOR`
  edits the whole cell in place (`CELL_BUFFER` its lines and cursor,
  `CELL_LAYOUT` where they fall on the screen) and `CELL_END` decides what
  Enter on its last line does, judged from the whole cell. `CELL_EDITOR`
  reads keys from an `EditorTerminal` and writes to it: `CONSOLE_TERMINAL`
  is this process's own, and a native program supplies another. The files
  that `cli/src/repl/ghul-project.json` and `host/ghul-project.json` list
  have to compile for native too, so they can't use `System`. For input that
  is not a terminal `CELL_INPUT` decides what each line does to the cell
  being entered: finished text submits unless, at a
  terminal, it ends on a statement written over several lines, which
  holds the cell open; a blank line submits (without showing the value
  after a held construct), and a line holding only `.` submits showing
  it. `INDENTATION` is where a new line starts and when a closing word
  steps it back out, `GHUL_LEXER` splits typed text into coloured runs
  with the playground editor grammar's word lists and never fails on
  half-typed input, and `PALETTE` / `COLOUR_CHOICE` / `BACKGROUND_QUERY`
  pick Light+ or Dark+ at the depth the terminal supports, from `--theme`,
  an OSC 11 query, `COLORFGBG` and `NO_COLOR`. The session needs
  `ghul.compiler` `MINIMUM_REPL_COMPILER` or newer, for `--submission`,
  `--check-complete` and `--compile-server`, and refuses to start on
  an older one rather than failing a cell at a time.
- `jupyter/` — the `ghul.jupyter` package: a Jupyter kernel, published as
  its own .NET tool (`ghul-jupyter`) so that NetMQ is a dependency of the
  kernel alone. `KERNEL` is the loop and the handlers, `CHANNEL` and
  `SIGNER` the wire format (framing at `<IDS|MSG>`, hex HMAC-SHA256 over
  the four JSON parts), `MESSAGES` and `CONTENT` what it sends, `JSON` the
  little of System.Text.Json it needs, `STREAM_WRITER` what a cell's
  console output goes to while it runs, `HEARTBEAT` the echo thread, and
  `KERNELSPEC` the `install`/`uninstall` verbs, and `CURSOR` the
  conversion between Jupyter's character offset into a cell and the line
  and column the session answers in. `PARENT_WATCH` is what
  keeps a kernel from outliving the front end that started it -
  `JPY_PARENT_PID` where Jupyter sets it, a parent that has become init
  otherwise - and `CLOSE_ONCE` settles which of the signal handler and
  the ordinary path out closes the session, since a kernel that is not
  closed leaves its compile server running. Cells are hosted through
  `ghul.repl.host`, and the compiler is found by `COMPILER_LOCATION` -
  `GHUL_COMPILER`, then the copy `ghul.cli` installs into its compiler
  store, then a store as an older `ghul.cli` installed one, then the path.
- `tests/jupyter-client/` — a front end, enough of one to drive the kernel
  over ZeroMQ from `tests/jupyter.sh`: kernel_info, cells that chain, a
  cell that does not compile, one that throws, one that writes,
  is_complete and shutdown, then a second run that leaves a kernel with
  no front end and checks it goes, and takes its compile server with it.
  It is a program rather than a unit test because it needs a kernel
  process and a compiler. It records the kernel's pid where the script
  can kill it, since a client killed before its own cleanup runs would
  otherwise leave one behind.
- `install.sh` — what a machine with no .NET installs: the AOT-compiled
  tool and the AOT-compiled compiler beside it, in one archive
  (`ghul-cli-<rid>.tar.gz`) that the release attaches alongside the
  packages. POSIX `sh`, `tar`, and `curl` or `wget`, and nothing else —
  no SDK, no runtime, no build tooling, since the two binaries are
  statically linked and run on the C library alone. `GHUL_CLI_RELEASES`
  and `GHUL_CLI_API` name another base for a mirror or a test, and
  `GHUL_CLI_RELEASES_INDEX` the recent-releases list it reads where the
  latest release has no archive for the platform (the arm64 one is optional
  for a release), to install the newest release that has. The tool is
  installed to `~/.local/opt/ghul` and the compiler it ships is copied into
  the compiler store the tool reads, which is the same single place every
  other compiler goes, so there is one cache to clear and one directory to
  look in. It says which version it put where.
  The REPL and the Jupyter kernel are not in this build:
  both host a session in this process and need a .NET runtime, so a
  machine that wants them installs the SDK and `dotnet tool install -g
  ghul.cli` instead. The release job checks the archive is exactly the
  tool and one compiler and that neither binary links a .NET runtime or a
  toolchain library, so what is installed cannot have grown a dependency.
- `project/` — the `ghul.project` package: a ghūl project's manifest.
  `MANIFEST` and the kinds, targets, options and dependencies a manifest
  describes; `MANIFEST_READER.read(text, path)` turns manifest text into
  either a `MANIFEST` or a `MANIFEST_PROBLEM` per fault, every fault
  rather than the first, and touches no file and no network itself;
  `MANIFEST_LOCATION.find_in(directory)` finds the `ghul-project.json` in
  one directory and does not search upwards. `PROJECT_LOADER` reads the
  project and picks its target - where a project lists both and none is
  named, `ghul build`/`ghul run` choose wasm on a machine with no .NET,
  since that is the one it can build, and otherwise leave it to the loader
  to ask which was meant - and `PROJECT_SCAFFOLD` writes a new project listing
  the targets it is handed, which `default_targets` makes native then wasm
  where ghul-llvm is released for the machine and wasm then native elsewhere,
  so a bare build of a new project is native wherever it can be.
  `SOURCE_SET` expands its source globs,
  `COMPILER_ARGUMENTS` is the one place the compiler's argument list is
  built (editors reuse it), and `PROJECT_BUILD` runs the compiler through
  a response file (`RESPONSE_FILE`) into `out/<target>/` (`out/<target>-debug/` with `--debug`); `PROJECT_RUN`
  runs the result with `dotnet`, or with `node` through the loader beside
  a wasm module. A dotnet build compiles in no runtime library: it
  references the `ghul.runtime` package's assembly at the release the
  manifest declares (`RUNTIME_ASSEMBLY`: the NuGet packages folder, then a
  download into the cache, with the compiler's own where no release is
  named), passed as `DOTNET_REFERENCES` with `--exclude-runtime-symbols` and
  `--reference`, plus `--sdk-ref-path` where `REFERENCE_ASSEMBLIES` finds no
  SDK pack; the assembly is copied beside the program, and
  `dotnet.invariant-globalization` is written into the runtimeconfig the
  compiler leaves there. NuGet packages, project references and framework
  references are refused with `BUILD_TARGETS.DOTNET_REFERENCES_UNSUPPORTED`.
  `RUNTIME_LIBRARY` supplies ghul-runtime, the one library
  carrying both the core and the runtime sources, to a wasm build at the
  release the manifest declares, through `LIBRARY_CACHE` (a tag fetched by
  `GIT` into a read-only per-user cache entry, found again with no `git`
  call). `LIBRARY_RESOLVER` picks the release: the highest one already held
  that the range admits, with the repository's releases listed only where
  none is. Nothing records the choice. `PROJECT_UPDATE` is what moves a
  project on, for `ghul update`; the wasm loader is its `ghul-core/host/loader.mjs`. `DEPENDENCY_LIBRARIES` supplies a
  wasm build the other source libraries the manifest's dependencies name,
  each after the libraries it depends on. `TEST_BUILD` turns a project into
  what `ghul test` builds: its `test` section's sources and libraries added,
  reflection on, and a generated entry chosen with `--entry`;
  `SNAPSHOT_RUN` runs the program against the `test.snapshots` cases that
  `SNAPSHOT_CASES` finds, judging each with `SNAPSHOT_COMPARE`, or writes
  their expectations for `--capture`;
  `TEST_PROGRESS` reads the runner's TAP from `PROJECT_RUN`'s line observer
  and writes ghul-test's progress files. `FILE_LOCK` is the advisory lock
  the cache and the CLI's script cache share. `EDITOR_FILES` writes what
  `ghul project response-file` hands an editor (the build's option groups
  from `COMPILER_ARGUMENTS.option_groups`, one a line, and the manifest's
  globs) and the compiler command `ghul project compiler` prints, as one
  line or, with `--json`, as a JSON array.
- `unit-tests/` — MSTest project covering the pure path/cache-key/
  runnable-by-default/stdin-marker/source-resolution logic.
- `tests/project.sh` — end-to-end test of `ghul build`, `ghul run`, `ghul new`
  and the editor files under a scratch `HOME`: a library, a bad manifest,
  a dotnet program and its editor response file, a NuGet package refused,
  an unlisted target, a missing manifest, the
  `--library` and `--compiler` overrides and the wasm compiler minimum. It
  then runs `tests/projects` with ghul-test against the CLI it built, on
  dotnet, wasm and, where there is a cc, llvm.
- `tests/projects/` — ghul-test project tests (a `ghul-cli` build configuration; `tests/projects/ghul-project.json` marks the directory a collection so the fixtures are not one project): programs
  for wasm, one listing dotnet, wasm and llvm that is built and run on
  each, ones depending on the source library in `tests/libraries`, and a
  build that fails, each with the output or diagnostics expected of it.
- `tests/update.sh` — end-to-end test of `ghul update`, given a Native AOT
  `ghul`: installs it with `install.sh` from a release mirror on the file
  system, then checks `--check`, an already-current install, a checksum
  mismatch that leaves the tool alone, an update to a newer release, and a
  project's libraries moving with it.
  The release job runs it, since only that job builds the AOT tool; locally,
  `dotnet publish cli/ghul-cli.ghulproj -c Release -r linux-x64
  -p:PublishAot=true -o <dir>` builds one, with `-p:CppCompilerAndLinker=gcc`
  on a machine with no clang.
- `tests/smoke.sh` — end-to-end test: builds the tool, points it at a real
  script under a scratch `HOME` with no `ghul.compiler` pre-installed, and
  drives it through the install/compile path, the cache path, each verb,
  the extensionless-file rules, stdin scripts, `--`, `--no-cache`, `cache
  clear`, `version`, and concurrent runs/installs against a fresh `HOME` to
  exercise the locking. This is what CI runs; run it locally the same way.

## Build and test

```sh
dotnet tool restore     # once after clone
dotnet build
dotnet test unit-tests
./tests/smoke.sh
```

## Conventions

- stdout is reserved for the run script's own output. Every subprocess this
  tool spawns for its own purposes (installing the compiler) has its stdout
  redirected and, on failure, forwarded to this tool's own stderr — never
  left to leak onto stdout.
- An unchanged script keeps the build it has, whatever is updated: the cache
  key is the script's text, the target and `SCRIPT_CACHE_FORMAT`, plus a
  compiler or ghul-llvm the environment names. A cached run looks up no
  version, starts no `git` and uses no network. Raise `SCRIPT_CACHE_FORMAT`
  when this tool can no longer run what an earlier one cached.
- A project's build doesn't start `git` or use the network if this machine
  has a release in each of its ranges. `tests/project.sh` checks it.
