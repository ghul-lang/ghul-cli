# ghul-editor-support

A source library for native programs that edit [ghūl](https://ghul.dev) source. The `ghul` command's REPL uses it too.

- `GHUL_LEXER.spans` finds the keywords, names, strings and comments in a text, and `PALETTE` has a color for each. They
  don't need a compiler, and they accept text that isn't finished. `COLOUR_CHOICE` chooses a palette for the terminal.
- `ANALYSIS_MESSAGES` makes the requests for a compiler that you run with `--analyse`, and reads its replies: the errors and
  warnings in your files, what a name is, and what can complete it. Your program starts the compiler, writes the requests to
  its input and reads the replies from its output, one line each.
- `COMPLETION_QUERY` finds the part of a name before the cursor, and the names that complete it.

Add it to `dependencies` in your `ghul-project.json`:

```json
"ghul-editor-support": { "git": "https://github.com/ghul-lang/ghul-cli", "version": ">=13.11.0", "directory": "editor-support" }
```
