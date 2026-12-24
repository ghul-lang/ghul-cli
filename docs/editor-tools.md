# tools for editors

Editors and other tools that analyze a project need to compile it the same
way its build does. `ghul project` has three commands for them. None of the
three builds the project:

```sh
ghul project response-file --output <path> [--source-globs <path>] [--target <name>] [--compiler-host <host>]
ghul project compiler [--json] [--compiler-host <host>]
ghul project show
```

## response-file

`ghul project response-file` writes the options a build passes to the
compiler, one option on each line with its value. It leaves out the output
and the project's own sources. The editor passes the file to the compiler as
`@<path>`.

For a wasm build, the file also holds the runtime library: its
`--library-source` declaration and its files.

`--source-globs <path>` also writes the manifest's source globs to `<path>`,
one on each line, relative to the manifest. The editor expands these globs
and watches the files they match.

If the manifest has a `test` section, both files include it: the response file
has the libraries in `test.dependencies`, and the globs include
`test.sources`. The editor can then analyze a test file together with the
project it tests.

When the manifest lists more than one target, `ghul` chooses the target like
this:

1. If you give `--target`, `ghul` uses that target.
2. Otherwise, if `GHUL_TARGET` is set, `ghul` uses that target.
3. Otherwise, `ghul` chooses the target the way a build does: the first
   target listed that the machine can build.

## compiler

`ghul project compiler` prints the command that runs the compiler the
project builds with. The command is the only line it writes to standard
output. If the compiler isn't installed yet, `ghul` installs it first.

`ghul` chooses the compiler the same way `ghul build` does: the newest
installed compiler that the project's `requires` accepts. If the installed
compiler is older than that, `ghul` updates it first.

Unless you name a host, the compiler is:

- on Linux x64 and arm64, the native compiler. It can serve analysis
  from release 71.11.5.
- everywhere else, the wasm-built compiler, run by Node.js. It can serve
  analysis from release 66.1.0.

The command names the program by the full path where `PATH` finds it. So a
client started with a different `PATH` still runs the same program.

`--json` prints the command as a JSON array of strings, with the program
first. A client can then start the command as it stands, without splitting a
command line.

## choosing the host

`--compiler-host` chooses how the compiler is run, for both
`response-file` and `compiler`. It takes `auto`, `dotnet`, `wasm` or
`native`, and it overrides `defaults.compiler-host`. An editor passes its own
setting here. With `auto`, `ghul` uses the configuration file's setting, and
if that isn't set, `ghul` makes the choice itself.

If the manifest has problems, both commands report them on standard error
and exit with a non-zero status.

## show

`ghul project show` prints the manifest in the current directory as JSON on
standard output, the way a build reads it: with the defaults of any
collection above it applied (see
[settings shared by a collection](projects.md#settings-shared-by-a-collection)).
It names the collection it took the defaults from on standard error.

A tool that needs a project's settings should read them from
`ghul project show`, or through the `ghul.project` library's
`PROJECT_LOADER.read_manifest`, instead of parsing `ghul-project.json`
itself.
