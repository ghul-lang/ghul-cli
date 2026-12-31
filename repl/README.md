# ghul.repl

[![CI](https://img.shields.io/github/actions/workflow/status/ghul-lang/ghul-cli/ci.yml?branch=main)](https://github.com/ghul-lang/ghul-cli/actions/workflows/ci.yml?query=branch%3Amain)
[![NuGet version (ghul.repl)](https://img.shields.io/nuget/v/ghul.repl.svg)](https://www.nuget.org/packages/ghul.repl/)
[![License](https://img.shields.io/github/license/ghul-lang/ghul-cli)](https://github.com/ghul-lang/ghul-cli/blob/main/LICENSE)
[![ghūl](https://img.shields.io/badge/gh%C5%ABl-100%25!-information)](https://ghul.dev)

The session behind a [ghūl](https://ghul.dev) read-eval-print loop. It keeps
track of the cells a user has submitted and works out what each new cell needs
in order to see them. It compiles nothing, loads nothing, runs nothing and
names no file: a host does those, so the same session works in a terminal, a
browser page and a notebook kernel.

## how a session works

A session is a list of accepted cells. A host compiles each cell as its own
library assembly, in its own namespace, with references to the assemblies of
the earlier cells.

The session writes a prelude of `use` lines in front of each new cell, so that
the cell can see the names the earlier cells defined. The prelude has one
`use` for each visible name, and that `use` names the cell that defined the
name most recently. A new definition of a name therefore replaces the old one
for later cells, and name lookup in the compiler works as it always does.

A function behaves differently if the host sets `records_steps` on the session.
Set it only for a compiler that has `--session-step`. Each request then
carries its cell number as `request.step`, which the host passes to the
compiler. The prelude imports a function from every cell that defined it,
going back to the last cell that defined the name as something other than a function. The compiler
calls the latest cell's function if two take the same arguments.

The prelude also repeats the `use` lines that earlier cells started with. It
starts with `use default`, unless the host creates the session with
`SESSION(false)`. It leaves out any import that the new cell writes itself, so
its length changes from cell to cell. Read the length from
`request.prelude_line_count`.

## using it

A host drives the session in three steps:

```ghul
let request = session.prepare(source)

// compile request.source, with request.references naming the earlier
// cells whose assemblies it needs. if the result is written to disk,
// name it `<request.name>.dll`

let loaded = Ghul.Repl.CELL_EXPORTS.read(assembly)
let outcome = session.accept(request, Ghul.Repl.CELL_REPLY(diagnostics, loaded))

if outcome.is_accepted then
    let run = Ghul.Repl.CELL_ENTRY.run(loaded)
fi
```

`CELL_EXPORTS.read` takes an assembly that the host has already loaded. A host
that holds its cells as bytes in one load context never writes them to disk.

The session accepts every cell that compiles, whatever the cell does when it
runs. So run a cell after the session accepts it.

## diagnostics

The host gives the compiler's diagnostics to the session in a `CELL_REPLY`. It
can give them as `CELL_DIAGNOSTIC` values, or as the lines the compiler wrote,
which the session parses.

`accept` returns the diagnostics in the form the user should see. Every
location in a cell, including a related location, names the cell by its label
(`cell-3`) and counts lines from the first line the user wrote.
`CELL_ERROR.describe` does the same for an exception that a cell threw.

## values

`CELL_DISPLAY.format` renders the value that a cell ended on, and returns
nothing for a cell that ended on a statement. It prints nothing itself, so
every host shows the same value in the same way.

Give it the runtime the cells run against with `use_runtime`. From
`ghul.runtime` 21.8.1 on, it renders the value with that runtime's `inspect`,
the same text a program gets from calling `inspect` itself. With an older
runtime, or none, it renders a collection one level deep, up to a limit on
the number of elements.

## in a native program

A native program can host a session too. It uses the library as a source
library, so add this to `dependencies` in its `ghul-project.json`:

```json
"ghul-repl": { "git": "https://github.com/ghul-lang/ghul-cli", "version": ">=13.7.0", "directory": "repl" }
```

The source library has the session, `CELL_TAIL`, `DIAGNOSTIC_VIEW` and the
classes below. It doesn't have `CELL_EXPORTS` or `CELL_DISPLAY`, which read
.NET assemblies. To make a `LOADED_CELL`, take the names from the `.cells.json`
file that the compiler writes with `--cell-link`, and pass `null` for
`globals`.

## commands and completion

`CELL_COMMANDS` runs the commands of `ghul repl`, such as `:cells`, `:change` and
`:type`. Write a class for your front end that implements `CommandHost`. The
class runs cells, reads and writes files, and asks the analyser:

```ghul
let commands = CELL_COMMANDS(host)

if CELL_COMMANDS.is_command(line) then
    await commands.run(line)
fi

let names = await commands.names(text, line_number, column)
```

`names` gives the names that can complete what is before a position, or `null`
if there isn't an analyser. Lines and columns count from 1. `COMPLETION_QUERY.extension`
gives what the names share after what is typed, and `COMPLETION_QUERY.columns`
lays them out. Your front end handles `:quit`, `:ref` and `:nuget` itself. List
the commands that it doesn't support in `missing`, and `:help` leaves them out.

A line such as `:cd "my files"` calls the function `cd`. For this, set
`LOADED_CELL.signatures` from the `signatures` of each cell in `.cells.json`, and
return the session's `functions_named` and `function_names` from your
`CommandHost`. To add a function of your own to the session, give its signatures to
`SESSION.bind`. In such a line, `CELL_COMMANDS.command_completions` completes a
command, a function's name or a word, and `word_start` gives the position of that
word. `complete_word` in your `CommandHost` gives what a word can be, such as the
paths of files. It gets the parameter that the word is for, with its attributes.
`describe_call` gives the function's signatures and its comment.

`ANALYSIS_REQUESTS` makes the requests for a compiler that runs with
`--analyse --submission`, and reads its replies. `NOTEBOOK` keeps the cells. The
commands use it to list them, edit them and run them again.

## editing cells at a terminal

A native program can also use the editor that `ghul repl` reads cells with. Add
these beside `ghul-repl`:

```json
"ghul-repl-host": { "git": "https://github.com/ghul-lang/ghul-cli", "version": ">=13.8.0", "directory": "host" },
"ghul-repl-editor": { "git": "https://github.com/ghul-lang/ghul-cli", "version": ">=13.8.0", "directory": "cli/src/repl" }
```

Write a class that implements `Ghul.Cli.Repl.EditorTerminal`, which reads keys,
writes text and gives the size of the terminal. Then make a `CELL_EDITOR` with
it, and call `read_cell` for each cell. `read_cell` returns `null` when the
input ends.

`CELL_END` decides whether Enter submits the cell. Give it a function that says
whether some text is complete. To keep history from one session to the next,
pass `CELL_EDITOR` a class that implements `KeptHistory`.

## requirements

The compiler needs to support `--submission`, `--reference` and `use default`:
`ghul.compiler` 59.8.0 or newer.
