# tools for editors

Two commands exist for editors and other tools that analyze a project the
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
Node.js, since an editor analyzes the project rather than running it.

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
[settings shared by a collection](projects.md#settings-shared-by-a-collection)), as JSON
on standard output, and names the collection it took them from on standard
error. A tool that needs a project's settings reads them from here, or through
the `ghul.project` library's `PROJECT_LOADER.read_manifest`, rather than
parsing `ghul-project.json` itself.
