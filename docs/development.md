# Development

How the library is laid out and how to test it and measure its coverage. The tool versions are pinned in `mise.toml` (Zig 0.16.0).

## Layout

```text
build.zig                 module, test and examples steps, and the coverage option
build.zig.zon             package description
src/
  root.zig                the public API: re-exports the types and functions programs use
  command.zig             Command: declaring, parsing, dispatching, errors, help output
  option.zig              Option and its settings
  option_flags.zig        splitting a flags string into its short and long flag
  argument.zig            Argument and its settings
  arg_parser.zig          ArgParser, Diagnostic and the built-in integer and float parsers
  value.zig               Value, ValueSource and helpers to copy, free, compare and print values
  help.zig                help layout and styling
  terminal_text.zig       escape codes, display width and word wrapping
  suggest_similar.zig     "Did you mean" suggestions
  camelcase.zig           option attribute names
  commander_error.zig     ErrorCode and CommanderError
  use_color.zig           NO_COLOR, FORCE_COLOR and CLICOLOR_FORCE
  *.test.zig              the unit tests of each file
examples/                 runnable programs, one per feature
  *.test.zig              the unit tests of each example
  examples.test.zig       the root of the examples' test binary
tests/forked_process.zig  runs a function in a forked child and collects its output and exit code
tests/forked_main.zig     runs a program's main in a forked child and checks how it ends
tests/unit_tests.zig      the root of the test binary of tests/forked_process.zig and tests/forked_main.zig
docs/                     user and developer docs
tools/coverage_check.zig  fails the coverage run when the tests leave a counted line unrun
.claude/commands/         the Claude Code command that upgrades the port
```

Each file of `src/` matches a file of commander.js `lib/`, as listed in [upgrading.md](upgrading.md).

## Tests

```sh
zig build test --summary all
```

`zig build test` runs a test binary for each of these: the library's tests, the examples' tests, the tests of the coverage check under `tools/` and the tests of the forked-process code under `tests/`. Zig runs only the tests of a test binary's root module, so each of these has its own.

A parse that stops ends the process, which a unit test cannot survive. Unit tests that parse set `exit_override` so the parse returns `error.CommanderError` instead. A test of the process ending itself runs the parse in a forked child with `tests/forked_process.zig` and checks the child's output and exit code.

Each example's tests run its `main` in a forked child with `tests/forked_main.zig`, once for each command line in the example's header comment, and check the output and exit code the header shows. `main` gets a `std.process.Init` built from the test's arguments and environment variables. Further tests cover the code those command lines leave unrun, such as an allocation that fails or a value the program never gives a function. The forked-process tests use Linux system calls, so they run on Linux only.

Every public function has unit tests. Functions that allocate are also tested with `std.testing.checkAllAllocationFailures`, which fails each allocation in turn and checks that nothing leaks. Declaration methods record an allocation failure instead of returning it, so a test function that declares but does not parse ends with `try program.check_definition();` to return the failure to `checkAllAllocationFailures`. A test that expects a definition error makes the declaration, then checks the error with `check_definition`. A command keeps only its first error, so each mistake a test checks needs a fresh command. Test cases follow the commander.js tests. Expected error messages and help text are copied from commander.js.

## Examples

```sh
zig build examples
```

builds every example into `zig-out/bin/`. Each example is listed in `example_names` in `build.zig`. Run one with `zig-out/bin/<name> --help`.

```sh
zig build run-example-<name> -- <arguments>
```

builds one example, installs it into `zig-out/bin/` and runs it with the arguments after `--`. `<name>` is the example's file name without `.zig`, for example `zig build run-example-options_common -- -d -s -p vegetarian`. When the example exits with an error, `zig build` reports the failed command and exits with an error too.

## Coverage

The unit tests must run every line of `src/`, `examples/` and `tools/`. [coverage.md](coverage.md) describes the coverage run and its check:

```sh
zig build test -Dcoverage=tmp/coverage
```

## Code style

Lines are at most 100 columns. `zig fmt` is not used, because it joins lines that are wrapped on purpose.
