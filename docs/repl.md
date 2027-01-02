# the REPL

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

## the two sessions

`ghul repl` starts one of two kinds of session:

- The native session compiles each cell to native code and runs it in a host
  process that keeps every earlier cell loaded. `ghul` installed with the
  install script uses this session, on Linux x64 and arm64. It compiles the
  library code that cells use once, keeps it in
  `~/.cache/ghul-cli/repl-start`, and compiles it again when the compiler or
  a library changes. The cache keeps the three most recently used copies.
- The .NET session compiles each cell to a .NET assembly and runs it inside
  `ghul`. `ghul` installed as a .NET tool uses this session, on every
  platform. `ghul repl --target native` starts the native session instead.

Both sessions need compiler 97.5.0 or later. With an older compiler,
`ghul repl` stops and tells you to run `ghul update`.

Everything on this page works the same in both sessions, except where a
section says otherwise.

## submitting a cell

A cell is finished when its last line produces a value, or when you say so.
The session submits a cell when you finish a line that is an expression or a
call, and then shows the value. So you can write a short program as one cell
that ends on the value you want:

```plaintext
1> let x = 123
 | let y = 2
 | x * y
int: 246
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

Sometimes the text has an error that no further typing can fix. The session
then waits until every block the text opens is closed, submits the cell, and
reports the errors. So for a mistake inside an `if`, a loop or a definition,
the session reports the error after you close the block, and the closing
lines stay part of the same cell.

## seeing a value

When a cell ends on a value, the session shows the value, so `names` above
doesn't need a `write_line`. When a cell ends on a statement, the session
doesn't show anything.

The session also doesn't show anything when you end a cell with a blank
line after a construct written over several lines, because a construct like
that usually does something rather than produce a value. To see its value,
end the cell with `.` or Alt-Enter:

```plaintext
3> if names.count > 2 then
 |     "several"
 | else
 |     "few"
 | fi
 | .
several
```

To show a value from partway through a cell, call `display` with it. The
session shows the value the same way it shows a cell's value, at the point
the cell reaches the call.

In a notebook, `display(value, id)` shows the value under an id, and
`update_display(value, id)` replaces what that id shows. A terminal can't
redraw a line it has already written, so at a terminal `update_display`
writes the new value as another line.

`display` and `update_display` come from the ghūl runtime, so you can use
them only when the session's compiler comes with ghul.runtime 21.11.0 or
newer.

In a notebook, when a value offers an image through `Ghul.Renderable`, as a
ghul.raster `IMAGE` does, the notebook shows the image beside the value's
text.

## reflection

In the native session, you can use reflection on a type that you mark with
`@reflected()`:

```plaintext
1> @reflected() class Pet(name: string public, age: int public)
2> (typeof Pet).get_properties() |> map(p => p.name) |> join(" ")
string: name age
```

In the .NET session, you can use reflection on every type.

## cell numbers

The session is a list of numbered cells, like a notebook. The prompt shows
the number of the next new cell. Every cell you submit gets a number,
including a cell that doesn't compile. A command such as `:cells` doesn't
get a number. When you run a cell again or edit it, it keeps its number.
Messages name a cell by its label, `cell-3` for the third cell.

`:cells` lists the cells as they now stand. For each cell it shows the first
line, how the cell last ended (`ok`, `failed`, `threw` or `interrupted`),
and `edited` if you have changed its text. `:cells 3` shows the whole of the
third cell.

`:redo 3` runs the third cell again, as it now stands, on the session as it
is. What it defines replaces what it defined before. Later cells keep what
they used when they ran, until you run them again.

`:redo 3..` runs the third cell, then every later cell whose last run went to
the end, in order. It skips the cells that failed, threw or were
interrupted, and it stops at the first cell that doesn't run to the end this
time. Use it after you redefine something that later cells used: it brings
those cells up to date.

`:change 3` puts the text of the third cell at the next prompt, where you can
change it. When you submit it, it replaces the third cell and runs on the
session as it is. It stays the third cell, and later cells aren't run again.
If the input isn't a terminal, the session reads the next cell from the
input, and that cell replaces the third cell.

`:replay 3` brings the native session back to how it was before the third
cell ran, then runs the third cell and the later cells as `:redo 3..` does.
The cells before the third aren't run again, so whatever they printed or
wrote isn't repeated. The session keeps the state after each of the last 20
cells. If it doesn't have the state from before the third cell, for example
because you have edited an earlier cell since, it goes back to the latest
state it has from before that cell. It names the cells that will run again
first, because what they do happens again. If it doesn't have any state from
before that cell, `:replay` says so and runs the cells on the session as it
is. The .NET session doesn't keep
earlier states, so `:replay` is for the native session only.

Going back doesn't undo what a cell did to a file. When the session goes back,
after `:replay`, Ctrl-C or a crash, the file stays as the later cells left it.
If a cell that runs again writes to a file the session still has open, it
writes after what is already there. If a cell wrote text to a file and the
session hadn't yet written that text out when it kept its state, the session
writes that text again. If you open a file, write it and close it in one cell,
running that cell again writes the file afresh.

The session can't keep its state while a thread that a cell started is still
running. After a cell that leaves a thread running, the session tells you so.
Until the thread ends, the session can only go back to how it was before that
cell. This applies if a cell crashes, or if you press Ctrl-C or use `:replay`.
`Net` and `Process` start a thread the first time a cell uses them, and that
thread doesn't end, so the session can't go back past that cell.

## calling a function with words

To call a function with words as its arguments, type `:` and the name of the
function, then the words:

```plaintext
1> total(numbers: int{}) => numbers |> sum()
2> :total 1 2 3
int: 6
3> greet(name: string) => "hello {name}"
4> :greet "Ada Lovelace"
string: hello Ada Lovelace
```

Spaces separate the words. To put a space in a word, put it in quotes. The
session reads each word by the type of its parameter:

- For a `string` or an `object`, it is the text of the word.
- For a number or a `bool`, the word has to be a value of that type.
- If the last parameter is a sequence of these, such as `int{}` or `string[]`,
  it takes all the words that are left.

If the function has more than one overload, the session calls the one that
takes the words. If there is an `f(int)` and an `f(string)`, `:f 5` can mean
either, so the session shows both calls and doesn't run them. A word is never an expression. For anything else, write the call
in ghūl.

Tab completes the names of functions after the `:`, and the paths of files in a
word for a `string`. F1 shows the function's signatures and its `///` comment.

You can call the functions that your cells define. For a function from a
library, write the call. If a command and a function have the same name, the
command runs. This works in the native session only, and needs version 98.6.0 or
later of the compiler.

## an earlier cell's value

When a cell ends on a value, later cells can use the value as `` `N ``.
N is the number of the cell:

```plaintext
1> 6 * 7
int: 42
2> `1 + 1
int: 43
```

- `` `N `` is the value cell N ended on the last time it ran. After you run
  the cell again with `:change`, `:redo` or `:replay`, `` `N `` is the value
  from that run.
- If the session goes back after a crash or Ctrl-C, each `` `N `` goes back
  with it.
- A cell that ends on a statement doesn't have a value, so you can't use
  `` `N `` for it.
- If you define `` `N `` yourself, for example with ``let `4 = "mine"``, the
  session uses your definition.
- In a notebook, `` `N `` is the value the notebook shows as `Out[N]`.

The session holds each cell's value, as it holds the variables a cell
defines, until you use `:reset`.

## imports

The session gives every cell the compiler's default imports
(`use default`), so a cell can use `write_line`, the pipes and the
collections without writing a `use`. `ghul repl --no-default-use` leaves the
default imports out. A `use` that you type applies to every later cell, as a
definition does:

```plaintext
1> use IO.Path.combine
 | combine("a", "b")
a/b
```

A cell can't declare a namespace. If you type one, the session reports an
error, and everything that you defined earlier is still there. Write the
definitions without the namespace.

## redefining a name

A new definition of a name replaces the old one for the cells that follow.
It doesn't change cells that have already run: they keep the definition
they were compiled with. The new definition can have a different type, so
`let x = 41` and a later `let x = "now a string"` both work.

A new definition can read the value it replaces. After `let x = 10, y = 20`,
the cell `let x = x + y` makes `x` 30.

A function is different if the new one takes other arguments: it adds an
overload, and the earlier function stays. After `f(x: int)` in one cell and
`f(s: string)` in a later one, a cell can call both `f(1)` and `f("a")`. A
new `f(x: int)` replaces the earlier `f(x: int)`. The compiler calls a function
that you define in place of a library function that takes the same
arguments, so your own `sqrt(x: double)` replaces `sqrt` from `use default`.

## errors

The session shows an error or a warning with the line it points at, and puts
carets under the part it means. At a terminal with color, errors are red and
warnings are yellow. When the same message applies at several places on one
line, the session shows the message once with a caret under each place:

```plaintext
5> nope + nope
cell-5: 1,1..1,5: error: symbol not found: nope
 1 | nope + nope
   | ^^^^   ^^^^
```

## editing

At a terminal you edit the whole cell in place, however many lines it has.

| key | what it does |
| --- | --- |
| Up, Down | move between the lines of the cell, and into history past its first or last line |
| Enter on the last line | submit the cell, or start a new line if the cell stays open. On a call that you haven't closed, close it and submit it |
| Enter on an earlier line | start a new line there |
| Alt-Enter | submit the cell from any line, and show the value it ends on |
| Backspace at the start of a line | join the line to the line above |
| Home, End, or Ctrl-A, Ctrl-E | go to the start or the end of the line |
| Ctrl-Left, Ctrl-Right, or Alt-B, Alt-F | move by a word |
| Ctrl-U, Ctrl-K | delete to the start or the end of the line |
| Ctrl-W | delete the word before the cursor |
| Ctrl-L | clear the screen |
| Tab | complete the name or the path at the cursor. At the start of an argument, show what the call takes |
| F1, Shift-Tab | show what the name at the cursor is |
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

## history

Up from the first line of a cell, and Down from the last line, step through
earlier cells. The session brings each one back whole. History includes the
cells of earlier sessions. The session keeps the last thousand cells in
`$XDG_STATE_HOME/ghul-cli/history`, or in `~/.local/state/ghul-cli/history`
when `XDG_STATE_HOME` is not set.

## completion

Tab completes the name at the cursor from everything the session has defined.
When more than one name fits, Tab writes in the part the names share and
lists them below the cell.

Tab again opens the list so that you can choose from it. Tab, Right and Down
move to the next name. Shift-Tab, Left and Up move back. The session writes
each name into the cell as you move to it. Enter keeps the name. Escape
restores what you typed. Any other key keeps the name and carries on typing.

If the name is a function's, Tab writes the `(` after it as well, and the
opening quote if the function's first argument has to be a string. If other
names start with the whole name, as `take_while` starts with `take`, the first
Tab lists them and the next writes the `(`.

At the start of an argument, after `(` or `,`, Tab shows the parameters of the
function below the cell, with the current one marked. If the function has
overloads, the one that fits best is first:

```plaintext
4> area(2.0, 
area(w: double, h: double) -> double
area(r: double) -> double
```

Tab again lists the names that you can write there.

In a string, Tab completes the names of files and directories. It writes a `/`
after a directory's name. To see names that start with a dot, type the dot.

You don't have to close a call that is one line. If the line only needs its
quotes and brackets closing, Enter closes them and submits the cell, so you can
type `area(2.0` or `read("notes.txt` and press Enter. To carry on with the call
on another line, end the line with a comma, an operator or an opening bracket.

## Ctrl-C

At the prompt, Ctrl-C sets aside the cell you are typing. The text stays on
the screen marked `^C`, and a new prompt with the same number replaces it.
The session hasn't submitted the cell, so the cell doesn't get a number and
`:cells` doesn't list it. Up brings it back from history. If you haven't
typed anything, Ctrl-C doesn't do anything.

While a cell is running, Ctrl-C interrupts it and brings the prompt back.
Interrupting a cell in a notebook does the same:

- The native session ends the cell and goes back to how it was before the
  cell ran, so nothing the interrupted cell did is kept: the session discards
  its definitions as well as its values. If it didn't keep that state, it
  keeps everything the earlier cells defined, and tells you.
- The .NET session keeps everything it has defined, including the
  definitions of the interrupted cell. .NET can't stop a running thread from
  outside, so the session abandons the cell rather than ending it. The cell
  might keep running in the background, using a core or writing output,
  until it finishes or the session ends. Asynchronous work that earlier cells
  started inside `Concurrency.run` is abandoned with it, so any future that
  this work would have completed never completes.

## commands

`:help` lists the commands. `:reset` starts a new session. `:quit` leaves.

In the native session, a cell that calls `exit` ends the REPL with the
status it gave, as it would end a program.

A cell that crashes takes down the process that runs your cells. The session
tells you, goes back to how it was before that cell, and carries on at the
next prompt with everything the earlier cells defined.
With ghul-llvm older than 1.21.0, the session restarts instead, and the
definitions and values from that cell and earlier ones are gone.

`:type EXPRESSION` shows the type of an expression without running it:

```plaintext
1> let answer = 41
 |
2> :type [answer, 1] |> map(n => "{n}")
Pipe[string]
```

When a submission ends on a value, the session shows the type of that
expression, as `:type` would show it, and then the value:

```plaintext
3> let x = {i for i in 0..5}
4> x
Pipe[int]: [0, 1, 2, 3, 4]
5> x |> count()
int: 5
```

`:types off` shows values without their types, and `:types on` shows them
again. When the analyzer can't answer, the session shows the value without
its type.

Tab, F1 and `:type` need `ghul.compiler` 59.9.0 or newer. With an older
compiler, the session shows values without their types.

The first time you use Tab, F1 or `:type`, or the first time a submission ends
on a value, the session starts a compiler in analysis mode.

In the .NET session, `:ref FILE` makes a .NET assembly available to every
later cell. `:nuget PACKAGE` does the same for a NuGet package and everything
the package depends on. It uses the latest stable release unless you write a
version after the name. Call a C# extension method as the static method it
is:

```plaintext
1> :nuget Humanizer.Core 2.14.1
restoring Humanizer.Core...
referenced Humanizer
1> Humanizer.StringHumanizeExtensions.humanize("some_long_identifier")
some long identifier
```

To restore a package, the session runs `dotnet publish` on a small project
that references it. `:reset` starts
a session with no references. The native session doesn't support `:ref` or
`:nuget` yet, and says so.

`:save FILE` writes every cell, as it now stands, to FILE, each after a
`// cell N` line. `:load FILE` submits the cells in FILE in order, each as a
new cell, and stops at the first cell that doesn't run to the end. If the
file doesn't have any `// cell N` lines, `:load` submits the whole file as
one cell.

## color

The session colors what you type as you type it. It uses the colors that
ghul.dev and the playground use: VS Code's Dark+ on a dark background and
Light+ on a light background.

The session asks the terminal for its background color. If the terminal
doesn't answer, the session reads `COLORFGBG`. If neither gives an answer, the
session uses the dark colors. `ghul repl --theme dark`, `--theme light` or
`--theme none` chooses the colors for it.

`COLORTERM` and `TERM` decide between 24-bit color, the 256-color palette
and the standard sixteen colors. The session doesn't use color when
`NO_COLOR` is set, or when the input or the output isn't a terminal.

## input from a pipe or a file

When the input isn't a terminal, the session reads it a line at a time,
without editing. The rules for submitting a cell are the same, with one
difference: a construct written over several lines submits the cell when it
closes. A `.` line and a line that ends in `\` work as they do at a terminal.

## a session for another program

`ghul repl --protocol` starts a session for another program to use rather than
a person. The program writes one JSON request per line to standard input, and
the session writes one JSON reply per line to standard output. It works with
both sessions, so `--target native` and `--target dotnet` take it as usual.

```json
{"id": 1, "op": "evaluate", "source": "6 * 7"}
{"id": 2, "op": "interrupt"}
{"id": 3, "op": "close"}
```

Each reply carries the `id` of its request, as it was written. `evaluate`
submits `source` as a cell, and its reply gives the cell's number and how it
ended:

```json
{"id":1,"cell":1,"status":"ok","type":"int","text":"42","output":"","error_output":"","diagnostics":[]}
```

- `status` is `ok`, `failed` (the cell didn't compile, so it doesn't declare
  anything), `threw`, `interrupted`, or `lost`. `lost` means the cell ended the
  process that runs the cells, by crashing or by calling `exit`. The session
  goes back to an earlier state, and the reply's `message` names it. If the
  cell called `exit`, the reply also has its `exit_status`.
- `type` and `text` are there if the cell ended on a value: `text` is the value
  as the terminal shows it.
- `threw` adds `exception`, the name of the exception's type, and `message`.
- `output` and `error_output` hold what the cell wrote to standard output and
  standard error.
- `diagnostics` lists what the compiler reported. Each has `severity`
  (`error` or `warning`), `code`, `message`, a `related` list, and `line`,
  `column`, `end_line` and `end_column` within the cell's text. A position in
  another file also has a `path`.

The session reads requests while a cell runs, so `interrupt` stops the running
cell straight away. Its reply has `was_running`, which is false if no cell was
running. `close` ends the session. The session also ends when its input
closes. A line that isn't a request with an `op` gets a reply with `status`
`error` and a `message`.

Standard output only carries replies. If a thread that a cell started writes
after the cell ends, that text goes to standard error, along with `ghul`'s own
messages.

## the compiler in the .NET session

The .NET session starts one compiler before the first prompt and keeps it
running for the whole session. `ghul repl --no-server` starts the compiler
again for each cell instead. If the running compiler fails or stops
answering, the session switches to this mode by itself and says so once.

## how a session is built

The session compiles each cell as its own small library and loads it. A later
cell can use the types, functions and variables of the cells before it,
including the ones whose names start with `_`. A member whose name starts
with `_` stays private to its class, as it does in any ghūl program. A later
cell can also add to a type from an earlier cell with `partial` or `impl`.

The session needs `ghul.compiler` 59.8.0 or newer, and says so if an older
compiler is installed. A later cell can use names that start with `_` only
with `ghul.runtime` 21.4.0 or newer.

Three packages make up the REPL:

- [`ghul.repl`](https://github.com/ghul-lang/ghul-cli/blob/main/repl/README.md)
  is the session: the cells it has accepted, the imports each new cell needs,
  and the names each compiled cell exports. It doesn't compile or run
  anything, so a browser page or a notebook kernel can use it with its own
  compiler.
- [`ghul.repl.host`](https://github.com/ghul-lang/ghul-cli/blob/main/host/README.md)
  compiles cells with the installed compiler, loads them and runs them: in
  the current process for the .NET session, or in a host process of its own
  for the native session. `ghul repl` uses it, and so can another program.
- [`ghul.jupyter`](https://github.com/ghul-lang/ghul-cli/blob/main/jupyter/README.md)
  is a Jupyter kernel built on both.
