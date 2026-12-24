# User guide

This guide is the commander.js README from "Declaring _program_ variable" onward, ported to Zig: the same sections in the same order, changed only where the Zig port differs. The [README](../README.md) has the installation and the quick start. The output shown comes from the programs in [examples/](../examples/), which `zig build examples` builds into `zig-out/bin`. `zig build run-example-<name> -- <arguments>` builds one and runs it.

For information about terms used in this document see: [terminology](terminology.md)

- [Declaring _program_ variable](#declaring-program-variable)
- [Options](#options)
  - [Common option types, boolean and value](#common-option-types-boolean-and-value)
  - [Default option value](#default-option-value)
  - [Other option types, negatable boolean and boolean|value](#other-option-types-negatable-boolean-and-booleanvalue)
  - [Required option](#required-option)
  - [Variadic option](#variadic-option)
  - [Version option](#version-option)
  - [More configuration](#more-configuration)
  - [Custom option processing](#custom-option-processing)
- [Commands](#commands)
  - [Command-arguments](#command-arguments)
    - [More configuration](#more-configuration-1)
    - [Custom argument processing](#custom-argument-processing)
  - [Action handler](#action-handler)
  - [Stand-alone executable (sub)commands](#stand-alone-executable-subcommands)
  - [Life cycle hooks](#life-cycle-hooks)
- [Automated help](#automated-help)
  - [Custom help](#custom-help)
  - [Display help after errors](#display-help-after-errors)
  - [Display help from code](#display-help-from-code)
  - [.name](#name)
  - [.usage](#usage)
  - [.description and .summary](#description-and-summary)
  - [.help_option(gpa, settings)](#help_optiongpa-settings)
  - [.help_command(gpa, settings)](#help_commandgpa-settings)
  - [Help Groups](#help-groups)
  - [More configuration](#more-configuration-2)
- [Custom event listeners](#custom-event-listeners)
- [Bits and pieces](#bits-and-pieces)
  - [.parse() and .parseAsync()](#parse-and-parseasync)
  - [Parsing Configuration](#parsing-configuration)
  - [Global options](#global-options)
  - [TypeScript](#typescript)
  - [createCommand()](#createcommand)
  - [Node options such as `--harmony`](#node-options-such-as---harmony)
  - [Debugging stand-alone executable subcommands](#debugging-stand-alone-executable-subcommands)
  - [npm run-script](#npm-run-script)
  - [Display error](#display-error)
  - [Override exit and output handling](#override-exit-and-output-handling)
  - [Additional documentation](#additional-documentation)
- [Support](#support)

## Declaring _program_ variable

This library exports a global `commander.program`, as commander.js exports `program`, which is convenient for quick programs. The program still frees it with `deinit` when done:

```zig
const program = &commander.program;
defer program.deinit(gpa);
```

Example file: [split.zig](../examples/split.zig)

For larger programs which may use commander in multiple ways, including unit testing, it is better to declare a local `commander.Command` value:

```zig
const std = @import("std");
const commander = @import("commander");

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };

    // ...declare options, arguments and subcommands...

    _ = try program.parse(gpa, init.io, argv, .{});
}
```

The code in the rest of this guide shows only the lines after `program.output`, where `stdout` is `&stdout_writer.interface`. Four things in this program are the same in every program:

- **Chaining.** Each function that declares part of a command returns the command it was called on, so calls chain as they do in commander.js. `command` returns the new subcommand, so a chain that starts with it configures the subcommand. Zig refuses to ignore a return value, so a call or a chain used as a statement starts with `_ =`. `parse` returns the command too, and can fail, so it takes `_ = try`.

- **Output.** The command writes help and the version to `output.out` and errors to `output.err`. Set them on the program before adding subcommands, because each subcommand copies the program's output settings when it is created. The command flushes the writers after each message.
- **Exiting.** After help, the version or an error, `parse` flushes the output writers and ends the process with the exit code, as commander.js calls `process.exit()`. The `try` on `parse` passes on other errors, such as the first error a declaration recorded (see [Options](#options)), or one an action returns. [Override exit and output handling](#override-exit-and-output-handling) shows how to carry on instead.
- **Memory.** Every function that allocates takes the allocator, `gpa`, as its first argument after the command. `program.deinit(gpa)` frees the program and everything in it: subcommands, options, arguments and parse results. The library borrows the strings you give it (names, flags, descriptions and the argument list), so they must outlive the program. String literals and the process argument list always do.

## Options

Options are defined with the `option` function, also serving as documentation for the options. Each option can have a short flag (single character) and a long name, separated by a comma, a space or a vertical bar (`|`). To allow a wider range of short-ish flags than just single characters, you may also have two long options.

```zig
_ = program
    .option(gpa, "-p, --port <number>", "server port number", .{})
    .option(gpa, "--trace", "add extra debugging output", .{})
    .option(gpa, "--ws, --workspace <name>", "use a custom workspace", .{});
```

The last argument holds the option's settings, an `OptionConfig`, described under [More configuration](#more-configuration). `option` returns the command, so the next call chains on it.

A declaration commander.js refuses with an `Error`, such as an option that reuses a flag of another option, records a `commander.DefinitionError`, such as `error.OptionFlagConflict`, in the command's `first_error` field. An allocation failure is recorded the same way. The command keeps only the first error, and every later declaration function on it returns the command without doing anything, so the rest of a chain is harmless. `parse` returns the recorded error before it reads the command line. `check_definition()` returns it without parsing, for a program or a test that checks its declaration. The command also keeps the commander.js message in its `definition_error` field and writes it to its error output as `Error: <message>`, the line node prints for the uncaught `Error`:

```Text
Error: Cannot add option '-p, --pizza' due to conflicting flag '-p'
-  already used by option '-p, --port <n>'
```

The parsed options can be accessed by calling `opts()` on a `Command` object, which returns a map from option name to value, or one at a time with `get_option_value`. The action handler reads them from its command.

Multi-word options like `--template-engine` are normalized to camelCase option names, resulting in keys such as `templateEngine`.

Each value is a `commander.Value`, a tagged union of `boolean`, `string`, `integer`, `float` and `list`. `get_option_value` returns null for an option with no value.

An option and its option-argument can be separated by a space, or combined into the same argument. The option-argument can follow the short option directly, or follow an `=` for a long option.

```sh
serve -p 80
serve -p80
serve --port 80
serve --port=80
```

You can use `--` to indicate the end of the options and any remaining arguments will be used without being interpreted.

By default, options on the command line are not positional and can be specified before or after other arguments.

There are additional related routines for when `opts()` is not enough:

- `opts_with_globals(gpa)` returns merged local and global option values
- `get_option_value(key)` and `set_option_value(gpa, key, value)` work with a single option value
- `get_option_value_source(key)` and `set_option_value_with_source(gpa, key, value, source)` include where the option value came from: `.default`, `.config`, `.env`, `.cli` or `.implied`

`set_option_value` and `set_option_value_with_source` return the command and record an allocation failure in `first_error`, like the declaration functions. An action or hook that must stop on that failure calls `try command.check_definition()` after them.

### Common option types, boolean and value

The two most used option types are a boolean option and an option which takes its value from the following argument (declared with angle brackets like `--expect <value>`). Both have no value unless specified on the command line.

Example file: [options_common.zig](../examples/options_common.zig)

```zig
_ = program
    .option(gpa, "-d, --debug", "output extra debugging", .{})
    .option(gpa, "-s, --small", "small pizza size", .{})
    .option(gpa, "-p, --pizza-type <type>", "flavour of pizza", .{});

_ = try program.parse(gpa, init.io, argv, .{});

const stdout = &stdout_writer.interface;
if (program.get_option_value("debug") != null) {
    try write_js_options(stdout, program.opts());
    try stdout.writeByte('\n');
}
try stdout.writeAll("pizza details:\n");
if (program.get_option_value("small") != null) {
    try stdout.writeAll("- small pizza size\n");
}
if (program.get_option_value("pizzaType")) |pizza_type| {
    try stdout.print("- {s}\n", .{pizza_type.string});
}
try stdout.flush();
```

`write_js_options` is a function of the example that prints the values the way `console.log` prints an object, so the output matches commander.js.

```console
$ options_common -p
error: option '-p, --pizza-type <type>' argument missing
$ options_common -d -s -p vegetarian
{ debug: true, small: true, pizzaType: 'vegetarian' }
pizza details:
- small pizza size
- vegetarian
$ options_common --pizza-type=cheese
pizza details:
- cheese
```

Multiple boolean short options may be combined following the dash and may be followed by a single short option taking a value.
For example, `-d -s -p cheese` may be written as `-ds -p cheese` or even `-dsp cheese`.

Options with an expected option-argument are greedy and will consume the following argument whatever the value.
So `--id -xyz` reads `-xyz` as the option-argument.

`program.parse(gpa, init.io, argv, .{})` processes the arguments, leaving any args not consumed by the program options in `program.args.items`. The argument list comes from `init.minimal.args`, as in [Declaring _program_ variable](#declaring-program-variable).

### Default option value

You can specify a default value for an option.

Example file: [options_defaults.zig](../examples/options_defaults.zig)

```zig
_ = program.option(gpa, "-c, --cheese <type>", "add the specified type of cheese", .{
    .default = .{
        .string = "blue",
    },
});

_ = try program.parse(gpa, init.io, argv, .{});

const cheese = program.get_option_value("cheese").?;
try stdout.print("cheese: {s}\n", .{cheese.string});
```

```console
$ options_defaults
cheese: blue
$ options_defaults --cheese stilton
cheese: stilton
```

### Other option types, negatable boolean and boolean|value

You can define a boolean option long name with a leading `no-` to set the option value to `false` when used.
Defined alone without a matching positive option, this also makes the option `true` by default.

Example file: [options_negatable.zig](../examples/options_negatable.zig)

```zig
_ = try program
    .option(gpa, "--no-sauce", "Remove sauce", .{})
    .option(gpa, "--cheese <flavour>", "cheese flavour", .{
        .default = .{
            .string = "mozzarella",
        },
    })
    .option(gpa, "--no-cheese", "plain with no cheese", .{})
    .parse(gpa, init.io, argv, .{});

const sauce = program.get_option_value("sauce").?;
const cheese = program.get_option_value("cheese").?;
var sauce_text: []const u8 = "no sauce";
if (sauce.boolean) {
    sauce_text = "sauce";
}
try stdout.print("You ordered a pizza with {s} and ", .{sauce_text});
switch (cheese) {
    .string => |flavour| try stdout.print("{s} cheese\n", .{flavour}),
    else => try stdout.writeAll("no cheese\n"),
}
```

```console
$ options_negatable
You ordered a pizza with sauce and mozzarella cheese
$ options_negatable --sauce
error: unknown option '--sauce'
(Did you mean --no-sauce?)
$ options_negatable --cheese=blue
You ordered a pizza with sauce and blue cheese
$ options_negatable --no-sauce --no-cheese
You ordered a pizza with no sauce and no cheese
```

You can specify an option which may be used as a boolean option but may optionally take an option-argument
(declared with square brackets, like `--optional [value]`).

Example file: [options_boolean_or_value.zig](../examples/options_boolean_or_value.zig)

```zig
_ = program.option(gpa, "-c, --cheese [type]", "Add cheese with optional type", .{});

_ = try program.parse(gpa, init.io, argv, .{});

if (program.get_option_value("cheese")) |cheese| {
    switch (cheese) {
        .string => |cheese_type| try stdout.print("add cheese type {s}\n", .{cheese_type}),
        else => try stdout.writeAll("add cheese\n"),
    }
} else {
    try stdout.writeAll("no cheese\n");
}
```

```console
$ options_boolean_or_value
no cheese
$ options_boolean_or_value --cheese
add cheese
$ options_boolean_or_value --cheese mozzarella
add cheese type mozzarella
```

Options with an optional option-argument are not greedy and will ignore arguments starting with a dash.
So `id` behaves as a boolean option for `--id -ABCD`, but you can use a combined form if needed like `--id=-ABCD`.
Negative numbers are special and are accepted as an option-argument.

For information about possible ambiguous cases, see [options taking varying arguments](options-in-depth.md).

### Required option

You may specify a required (mandatory) option using `required_option`. The option must have a value after parsing, usually specified on the command line, or perhaps from a default value (e.g., from environment).

The function is otherwise the same as `option` in format, taking flags, description and settings for a default value or custom processing.

Example file: [options_required.zig](../examples/options_required.zig)

```zig
_ = program.required_option(gpa, "-c, --cheese <type>", "pizza must have cheese", .{});

_ = try program.parse(gpa, init.io, argv, .{});
```

```console
$ options_required
error: required option '-c, --cheese <type>' not specified
```

### Variadic option

You may make an option variadic by appending `...` to the value placeholder when declaring the option. On the command line you
can then specify multiple option-arguments and the parsed option value will be a `list`. The extra arguments
are read until the first argument starting with a dash. The special argument `--` stops option processing entirely. If a value
is specified in the same argument as the option, then no further values are read.

Example file: [options_variadic.zig](../examples/options_variadic.zig)

```zig
_ = program
    .option(gpa, "-n, --number <numbers...>", "specify numbers", .{})
    .option(gpa, "-l, --letter [letters...]", "specify letters", .{})
    .argument(gpa, "[operand]", "", .{});

_ = try program.parse(gpa, init.io, argv, .{});

try stdout.writeAll("Options:  ");
try write_js_options(stdout, program.opts());
try stdout.writeAll("\nRemaining arguments:  ");
try write_js_strings(stdout, program.args.items);
try stdout.writeByte('\n');
```

```console
$ options_variadic -n 1 2 3 --letter a b c
Options:  { number: [ '1', '2', '3' ], letter: [ 'a', 'b', 'c' ] }
Remaining arguments:  []
$ options_variadic --letter=A -n80 operand
Options:  { letter: [ 'A' ], number: [ '80' ] }
Remaining arguments:  [ 'operand' ]
$ options_variadic --letter -n 1 -n 2 3 -- operand
Options:  { letter: true, number: [ '1', '2', '3' ] }
Remaining arguments:  [ 'operand' ]
```

For information about possible ambiguous cases, see [options taking varying arguments](options-in-depth.md).

### Version option

The optional `version` function adds handling for displaying the command version. The default option flags are `-V` and `--version`. When used, the command prints the version number and exits.

```zig
_ = program.version(gpa, "0.8.0", .{});
```

```console
$ string_util -V
0.8.0
```

You may change the flags and description in the settings passed to the `version` function, using
the same syntax for flags as the `option` function.

```zig
_ = program.version(gpa, "0.0.1", .{
    .flags = "-v, --vers",
    .description = "output the current version",
});
```

Example file: [custom_version.zig](../examples/custom_version.zig)

### More configuration

You can add most options using the `option` function and its settings, but there are some additional features available
for less common cases. Each one is a setting in the option's `OptionConfig`:

Example files: [options_extra.zig](../examples/options_extra.zig), [options_env.zig](../examples/options_env.zig), [options_conflicts.zig](../examples/options_conflicts.zig), [options_implies.zig](../examples/options_implies.zig), [options_choices.zig](../examples/options_choices.zig)

```zig
_ = program
    .option(gpa, "-s, --secret", "", .{
        .hidden = true,
    })
    .option(gpa, "-t, --timeout <delay>", "timeout in seconds", .{
        .default = .{
            .integer = 60,
        },
        .default_description = "one minute",
    })
    .option(gpa, "-d, --drink <size>", "drink cup size", .{
        .choices = &.{ "small", "medium", "large" },
    })
    .option(gpa, "-p, --port <number>", "port number", .{
        .env = "PORT",
    })
    .option(gpa, "--donate [amount]", "optional donation in dollars", .{
        .preset = .{
            .string = "20",
        },
        .parser = commander.parsers.float,
    })
    .option(gpa, "--disable-server", "disables the server", .{
        .conflicts = &.{"port"},
    })
    .option(gpa, "--free-drink", "small drink included free ", .{
        .implies = &.{
            .{
                .name = "drink",
                .value = .{
                    .string = "small",
                },
            },
        },
    });
```

```console
$ options_extra --help
Usage: options_extra [options]

Options:
  -t, --timeout <delay>  timeout in seconds (default: one minute)
  -d, --drink <size>     drink cup size (choices: "small", "medium", "large")
  -p, --port <number>    port number (env: PORT)
  --donate [amount]      optional donation in dollars (preset: "20")
  --disable-server       disables the server
  --free-drink           small drink included free
  -h, --help             display help for command

$ options_extra --drink huge
error: option '-d, --drink <size>' argument 'huge' is invalid. Allowed choices are small, medium, large.

$ PORT=80 options_extra --donate --free-drink
Options:  { timeout: 60, donate: 20, freeDrink: true, port: '80', drink: 'small' }

$ options_extra --disable-server --port 8000
error: option '--disable-server' cannot be used with option '-p, --port <number>'
```

The library reads no environment. The program reads each option's environment variable and gives the value to the option in `env_value` before `parse`. The parse then uses it as commander.js uses the variable:

```zig
for (program.options.items) |each_option| {
    if (each_option.env_var) |env_var| {
        each_option.env_value = init.environ_map.get(env_var);
    }
}
_ = try program.parse(gpa, init.io, argv, .{});
```

The options of subcommands need their values too. [option_env.zig](../examples/option_env.zig) sets them for every command.

You can also construct an `Option` explicitly with `commander.Option.create`, set it up with its functions (`default`, `preset`, `env`, `choices`, `conflicts`, `implies`, `arg_parser`, `make_option_mandatory`, `hide_help` and `help_group`), then add it with `add_option`. `Option.create` returns an error union, as `new Option()` can throw, and the option's functions return the option, so they chain. `add_option` takes ownership of the option whatever happens: when it refuses the option, it records the error and frees the option. Use the option after the call only when `check_definition` returns no error. `add_option` stores the option's default, so set the default first.

```zig
_ = program
    .add_option(gpa, (try commander.Option.create(gpa, "-s, --secret", "")).hide_help(true))
    .add_option(gpa, (try commander.Option.create(gpa, "-t, --timeout <delay>", "timeout in seconds"))
        .default(.{ .integer = 60 }, "one minute"));
```

Specify a required (mandatory) option using the `.mandatory = true` setting, or the `Option` function `make_option_mandatory(true)`. This matches the `Command` function [`required_option`](#required-option).

### Custom option processing

You may specify a function to do custom processing of option-arguments, as the `.parser` setting. The function receives the user specified option-argument and the previous value for the option, in its `commander.ArgParserInput`. It returns the new value for the option.

This allows you to coerce the option-argument to the desired type, or accumulate values, or do entirely custom processing.

You can optionally specify the default/starting value for the option with the `.default` setting.

A parser rejects an option-argument with `input.diagnostic.reject`, the Zig form of throwing `InvalidArgumentError`. Any other error it returns stops the parse and is returned from `parse`. A parser that returns a `list` allocates it with `gpa`. The command takes ownership of it. The parser's `context` field carries data the parser reads.

Example file: [options_custom_processing.zig](../examples/options_custom_processing.zig)

```zig
fn my_parse_int(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    _ = context;
    const parsed = try commander.parsers.integer.parse_fn(gpa, null, input);
    if (parsed == .float) {
        if (std.math.isNan(parsed.float)) {
            return input.diagnostic.reject(gpa, "Not a number.", .{});
        }
    }
    return parsed;
}

fn increase_verbosity(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    _ = gpa;
    _ = context;
    return .{
        .integer = input.previous.?.integer + 1,
    };
}

fn collect(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    _ = context;
    return commander.append_value(gpa, input.previous, .{
        .string = input.value.?,
    });
}

// ...split_comma_separated_list splits the option-argument at each comma into a list...

_ = program
    .option(gpa, "-f, --float <number>", "float argument", .{
        .parser = commander.parsers.float,
    })
    .option(gpa, "-i, --integer <number>", "integer argument", .{
        .parser = .{
            .parse_fn = my_parse_int,
        },
    })
    .option(gpa, "-v, --verbose", "verbosity that can be increased", .{
        .parser = .{
            .parse_fn = increase_verbosity,
        },
        .default = .{
            .integer = 0,
        },
    })
    .option(gpa, "-c, --collect <value>", "repeatable value", .{
        .parser = .{
            .parse_fn = collect,
        },
        .default = .{
            .list = &.{},
        },
    })
    .option(gpa, "-l, --list <items>", "comma separated list", .{
        .parser = .{
            .parse_fn = split_comma_separated_list,
        },
    });

_ = try program.parse(gpa, init.io, argv, .{});

if (program.get_option_value("float")) |float| {
    try stdout.writeAll("float: ");
    try commander.write_value_text(stdout, float);
    try stdout.writeByte('\n');
}
if (program.get_option_value("integer")) |integer| {
    try stdout.writeAll("integer: ");
    try commander.write_value_text(stdout, integer);
    try stdout.writeByte('\n');
}
const verbose = program.get_option_value("verbose").?;
if (verbose.integer > 0) {
    try stdout.print("verbosity: {d}\n", .{verbose.integer});
}
const collected = program.get_option_value("collect").?;
if (collected.list.len > 0) {
    try write_js_strings(stdout, collected.list);
}
if (program.get_option_value("list")) |list| {
    try write_js_strings(stdout, list.list);
}
```

`commander.parsers.integer` and `commander.parsers.float` are the Zig form of passing `parseInt(value, 10)` and `parseFloat(value)`. They read the number at the start of the text, after any whitespace, and ignore what follows it, so `12abc` gives `12`. Text with no number at the start gives `NaN`, a `.float` that `std.math.isNan` is true for. `parsers.integer` gives an `.integer`, or a `.float` for `NaN`, for `-0` and for a number beyond 2^53, which a JavaScript number holds only as a rounded value. `parsers.float` always gives a `.float`. `my_parse_int` rejects `NaN` with "Not a number.", as the commander.js example does. `commander.write_value_text` writes a value as JavaScript's `String()` does, so `100`, `2.5` and `NaN` print as a commander.js program prints them.

A parser also runs for a flag that takes no value, with `input.value` null, which is how `increase_verbosity` counts.

```console
$ options_custom_processing -f 1e2
float: 100
$ options_custom_processing --integer 2
integer: 2
$ options_custom_processing --integer x
error: option '-i, --integer <number>' argument 'x' is invalid. Not a number.
$ options_custom_processing -f 2.5kg --integer 12abc
float: 2.5
integer: 12
$ options_custom_processing -v -v -v
verbosity: 3
$ options_custom_processing -c a -c b -c c
[ 'a', 'b', 'c' ]
$ options_custom_processing --list x,y,z
[ 'x', 'y', 'z' ]
```

## Commands

You can specify (sub)commands using `command` or `add_command`. They are implemented using an `action` handler attached to the command. commander.js can also implement a subcommand as a stand-alone executable file; this port does not support that (see [Faithfulness](faithfulness.md)).

Subcommands may be nested. Example file: [nested_commands.zig](../examples/nested_commands.zig).

In the name passed to `command` you specify the command name. You may append the command-arguments after the command name, or specify them separately using `argument`. The arguments may be `<required>` or `[optional]`. The last argument may also be `variadic...`.

You can use `add_command` to add an already configured subcommand to the program.

For example:

```zig
// Command implemented using action handler (description is set separately from `command`).
// Returns the new command for configuring.
_ = program
    .command(gpa, "clone <source> [destination]", .{})
    .description("clone a repository into a newly created directory")
    .action(clone_action);

// Command prepared separately with `commander.Command.create`.
// Returns the program for adding more commands.
_ = program
    .add_command(gpa, try make_build_command(gpa), .{});
```

When `command` cannot make the subcommand, for example because the name clashes with another command's or an allocation fails, it records the error on the parent and returns `commander.inert_command`, a shared command whose functions do nothing. The rest of the chain is then harmless, and `parse` returns the parent's error. Compare the result with `commander.inert_command` to find out at once. Never pass it to `add_command` or `deinit`.

`add_command` takes ownership of the subcommand whatever happens: when it refuses the subcommand, it records the error and frees the subcommand. Use the subcommand after the call only when `check_definition` returns no error.

Configuration options can be passed with the call to `command` and `add_command`. Specifying `.hidden = true` will
remove the command from the generated help output. Specifying `.is_default = true` will run the subcommand if no other
subcommand is specified. (Example file: [default_command.zig](../examples/default_command.zig).)

You can add alternative names for a command with `alias`. (Example file: [alias.zig](../examples/alias.zig).)

`command` automatically copies the inherited settings from the parent command to the newly created subcommand. This is only done during creation; any later setting changes to the parent are not inherited.

For safety, `add_command` does not automatically copy the inherited settings from the parent command. There is a helper routine `copy_inherited_settings` for copying the settings when they are wanted: `_ = build.copy_inherited_settings(&program)`, before `add_command`.

### Command-arguments

For subcommands, you can specify the argument syntax in the call to `command` (as shown above).

Alternatively, you can instead use the following function. To configure a command, you can use `argument` to specify each expected command-argument.
You supply the argument name and a description. The argument may be `<required>` or `[optional]`.
You can specify a default value for an optional command-argument.

Example file: [argument.zig](../examples/argument.zig)

```zig
_ = program
    .version(gpa, "0.1.0", .{})
    .argument(gpa, "<username>", "user to login", .{})
    .argument(gpa, "[password]", "password for user, if required", .{
        .default = .{
            .string = "no password given",
        },
    })
    .action(login_action);

fn login_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const username = command.processed_args.items[0].?.string;
    const password = command.processed_args.items[1].?.string;
    const writer = command.output.out.?;
    try writer.print("username: {s}\n", .{username});
    try writer.print("password: {s}\n", .{password});
    try writer.flush();
}
```

After the parse, `command.processed_args.items` holds a value for each declared argument in order: the command-argument, its default, or null for an optional argument that was not given and has no default.

The last argument of a command can be variadic: _only_ the last argument. To make an argument variadic, append `...` to the argument name.

A variadic argument's value is a `list`.

```zig
_ = program
    .version(gpa, "0.1.0", .{})
    .command(gpa, "rmdir", .{})
    .argument(gpa, "<dirs...>", "", .{})
    .action(rmdir_action);

fn rmdir_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const dirs = command.processed_args.items[0].?.list;
    const writer = command.output.out.?;
    for (dirs) |dir| {
        try writer.print("rmdir {s}\n", .{dir.string});
    }
    try writer.flush();
}
```

There is a convenience function to add multiple arguments at once, but without descriptions:

```zig
_ = program.arguments(gpa, "<username> <password>");
```

#### More configuration

There are some additional features available in the argument's settings, an `ArgumentConfig`, for less common cases: `.choices`, `.default`, `.default_description` and `.parser`. You can also construct an `Argument` explicitly with `commander.Argument.create`, set it up with its functions, then add it with `add_argument`. `Argument.create` returns an error union and the argument's functions return the argument, so they chain. `add_argument` takes ownership of the argument whatever happens, as `add_option` does.

Example file: [arguments_extra.zig](../examples/arguments_extra.zig)

```zig
_ = program
    .add_argument(gpa, (try commander.Argument.create(gpa, "<drink-size>", "drink cup size"))
        .choices(&.{ "small", "medium", "large" }))
    .add_argument(gpa, (try commander.Argument.create(gpa, "[timeout]", "timeout in seconds"))
        .default(.{ .integer = 60 }, "one minute"));
```

#### Custom argument processing

You may specify a function to do custom processing of command-arguments (like for option-arguments).
The function receives the user specified command-argument and the previous value for the argument.
It returns the new value for the argument.

The processed argument values are saved in `processed_args`, which the action handler reads.

You can optionally specify the default/starting value for the argument with the `.default` setting.

Example file: [arguments_custom_processing.zig](../examples/arguments_custom_processing.zig)

```zig
_ = program
    .command(gpa, "add", .{})
    .argument(gpa, "<first>", "integer argument", .{
        .parser = .{
            .parse_fn = my_parse_int,
        },
    })
    .argument(gpa, "[second]", "integer argument", .{
        .parser = .{
            .parse_fn = my_parse_int,
        },
        .default = .{
            .integer = 1000,
        },
    })
    .action(add_action);

fn add_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const first = number_of(command.processed_args.items[0].?);
    const second = number_of(command.processed_args.items[1].?);
    const writer = command.output.out.?;
    try commander.write_number_text(writer, first);
    try writer.writeAll(" + ");
    try commander.write_number_text(writer, second);
    try writer.writeAll(" = ");
    try commander.write_number_text(writer, first + second);
    try writer.writeByte('\n');
    try writer.flush();
}
```

`my_parse_int` is the parser from [Custom option processing](#custom-option-processing). `number_of` in the example file turns an `.integer` or `.float` into the `f64` a JavaScript number holds, so the sum rounds as it does in commander.js, and `commander.write_number_text` writes it as JavaScript's `String()` does.

### Action handler

The action handler gets passed the allocator and the I/O given to `parse`, and the command object itself. It reads the command-arguments from `command.processed_args.items` and the parsed options from `command.opts()` or `command.get_option_value`.

Example file: [thank.zig](../examples/thank.zig)

```zig
_ = program
    .argument(gpa, "<name>", "", .{})
    .option(gpa, "-t, --title <honorific>", "title to use before name", .{})
    .option(gpa, "-d, --debug", "display some debugging", .{})
    .action(thank_action);

pub fn thank_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    if (command.get_option_value("debug") != null) {
        const err_writer = command.output.err.?;
        try err_writer.print("Called {s} with options ", .{command.get_name()});
        try write_js_options(err_writer, command.opts());
        try err_writer.writeByte('\n');
        try err_writer.flush();
    }
    const name = command.processed_args.items[0].?.string;
    const writer = command.output.out.?;
    try writer.writeAll("Thank-you ");
    if (command.get_option_value("title")) |title| {
        try writer.print("{s} ", .{title.string});
    }
    try writer.print("{s}\n", .{name});
    try writer.flush();
}
```

The handler works with the command directly, as a commander.js function expression does with `this`. `command.args.items` holds the command-arguments as text.

Example file: [action_this.zig](../examples/action_this.zig)

```zig
_ = program
    .command(gpa, "serve", .{})
    .argument(gpa, "<script>", "", .{})
    .option(gpa, "-p, --port <number>", "port number", .{
        .default = .{
            .string = "80",
        },
    })
    .action(serve_action);

fn serve_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const writer = command.output.err.?;
    try writer.print("Run script {s} on port {s}\n", .{
        command.args.items[0],
        command.get_option_value("port").?.string,
    });
    try writer.flush();
}
```

Zig has no closures and an action takes no context, so an action that needs the program's state reads it from where the program keeps it, such as a global variable that the program sets before calling `parse`.

```zig
const Counter = struct {
    count: u32 = 0,
};

var counter: Counter = .{};

_ = program
    .command(gpa, "count", .{})
    .action(count_action);

fn count_action(gpa: std.mem.Allocator, io: std.Io, command: *commander.Command) anyerror!void {
    _ = gpa;
    _ = io;
    _ = command;
    counter.count += 1;
}
```

An error the action returns stops the parse and is returned from `parse`.

commander.js also takes an `async` action handler with `.parseAsync()`, which this port leaves out, because Zig has no promises: an action that does asynchronous work waits for it with `std.Io` before it returns.

A command's options and arguments on the command line are validated when the command is used. Any unknown options, missing arguments or excess arguments will be reported as an error.

You can suppress the unknown option check with `allow_unknown_option(true)`. You can suppress the excess arguments check with `allow_excess_arguments(true)`.

### Stand-alone executable (sub)commands

This port does not support stand-alone executable subcommands, where commander.js runs a subcommand as a separate program. Implement each subcommand with an action handler instead. See [Faithfulness](faithfulness.md#not-supported).

### Life cycle hooks

You can add callback hooks to a command for life cycle events.

Example file: [hook.zig](../examples/hook.zig)

```zig
_ = program
    .option(gpa, "-t, --trace", "display trace statements for commands", .{})
    .hook(gpa, .pre_action, .{
        .hook_fn = trace,
    });

fn trace(
    gpa: std.mem.Allocator,
    io: std.Io,
    context: ?*anyopaque,
    this_command: *commander.Command,
    action_command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    _ = context;
    if (this_command.get_option_value("trace") != null) {
        const writer = this_command.output.out.?;
        try writer.print("About to call action handler for subcommand: {s}\n", .{action_command.get_name()});
        // ...write the arguments and options of action_command...
        try writer.flush();
    }
}
```

The hook is an ordinary function; commander.js `async` hooks are left out. You can add multiple hooks per event.

The supported events are:

| event name | when hook called | callback parameters |
| :-- | :-- | :-- |
| `.pre_action`, `.post_action` | before/after action handler for this command and its nested subcommands | `(gpa, io, context, this_command, action_command)` |
| `.pre_subcommand` | before parsing direct subcommand | `(gpa, io, context, this_command, subcommand)` |

For an overview of the life cycle events, see [parsing life cycle and hooks](parsing-and-hooks.md).

## Automated help

The help information is auto-generated based on the information commander already knows about your program. The default
help option is `-h,--help`.

Example file: [pizza.zig](../examples/pizza.zig)

```console
$ pizza --help
Usage: pizza [options]

An application for pizza ordering

Options:
  -p, --peppers        Add peppers
  -c, --cheese <type>  Add the specified type of cheese (default: "marble")
  -C, --no-cheese      You do not want any cheese
  -h, --help           display help for command
```

A `help` command is added by default if your command has subcommands. It can be used alone, or with a subcommand name to show
further help for the subcommand. These are effectively the same if the `shell` program has implicit help:

```sh
shell help
shell --help

shell help spawn
shell spawn --help
```

Long descriptions are wrapped to fit the available width. (However, a description that includes a line-break followed by whitespace is assumed to be pre-formatted and not wrapped.)

### Custom help

You can add extra text to be displayed along with the built-in help.

Example file: [custom_help_text.zig](../examples/custom_help_text.zig)

```zig
_ = program.option(gpa, "-f, --foo", "enable some foo", .{});

_ = program.add_help_text(gpa, .after, .{
    .text = "\n\nExample call:\n  $ custom_help_text --help",
});
```

Yields the following help output:

```Text
Usage: custom_help_text [options]

Options:
  -f, --foo   enable some foo
  -h, --help  display help for command


Example call:
  $ custom_help_text --help
```

The positions in order displayed are:

- `.before_all`: add to the program for a global banner or header
- `.before`: display extra information before built-in help
- `.after`: display extra information after built-in help
- `.after_all`: add to the program for a global footer (epilog)

The positions `.before_all` and `.after_all` apply to the command and all its subcommands.

Example files: [custom_help_text_all.zig](../examples/custom_help_text_all.zig) uses every position and a function, and [deploy.zig](../examples/deploy.zig) adds text to the help of a subcommand.

The third parameter can be `.text`, or `.generator`, a function returning a string. The function is passed a `commander.HelpTextContext` for your convenience, with its `context` pointer. The properties are:

- `is_error`: a boolean for whether the help is being displayed due to a usage error
- `command`: the `Command` which is displaying the help

### Display help after errors

The default behaviour for usage errors is to just display a short error message.
You can change the behaviour to show the full help or a custom help message after an error.

```zig
_ = program.show_help_after_error(.help);
// or
_ = program.show_help_after_error(.{
    .message = "(add --help for additional information)",
});
```

```console
$ pizza --unknown
error: unknown option '--unknown'
(add --help for additional information)
```

The default behaviour is to suggest correct spelling after an error for an unknown command or option. You
can disable this.

```zig
_ = program.show_suggestion_after_error(false);
```

```console
$ pizza --hepl
error: unknown option '--hepl'
(Did you mean --help?)
```

### Display help from code

`help(gpa, .{})`: display help information and exit immediately. You can optionally pass `.{ .is_error = true }` to display on the error output and exit with an error status.

`output_help(gpa, .{})`: output help information without stopping. You can optionally pass `.{ .is_error = true }` to display on the error output.

`help_information(gpa, .{})`: get the built-in command help information as a string for processing or displaying yourself. The caller owns the string and frees it with `gpa`.

`output_help_with_callback(gpa, callback)` and `help_with_callback(gpa, callback)` are the [deprecated](deprecated.md#callback-to-cmdhelp-and-cmdoutputhelp) commander.js `.outputHelp(cb)` and `.help(cb)`, which write the text the callback returns in place of the help.

### .name

The command name appears in the help.

You may specify the program name using `name` or in `commander.Command.create`. `get_name()` returns it. For the program, Commander will
fall back to using the script name from the full arguments passed into `parse`, without its extension. However, the script name varies
depending on how your program is launched, so you may wish to specify it explicitly.

```zig
_ = program.name("pizza");
const pm = try commander.Command.create(gpa, "pm");
```

Subcommands get a name when specified using `command`. If you create the subcommand yourself to use with `add_command`,
then set the name using `name` or in `commander.Command.create`.

### .usage

This allows you to customise the usage description in the first line of the help. Given:

```zig
_ = program
    .name("my-command")
    .usage("[global options] command");
```

The help will start with:

```Text
Usage: my-command [global options] command
```

`get_usage(gpa)` returns the usage text, custom or built from the declaration. The caller owns the text and frees it with `gpa`.

### .description and .summary

The description appears in the help for the command. You can optionally supply a shorter
summary to use when listed as a subcommand of the program.

```zig
_ = program
    .command(gpa, "duplicate", .{})
    .summary("make a copy")
    .description(
    \\Make a copy of the current project.
    \\This may require additional disk space.
);
```

Example files: [description.zig](../examples/description.zig), [custom_help_description.zig](../examples/custom_help_description.zig)

### .help_option(gpa, settings)

By default, every command has a help option. You may change the default help flags and description. Turn the built-in help option off with `enable_help_option(gpa, false)`, and back on with `enable_help_option(gpa, true)`, which keeps flags and a description set with `help_option`.

```zig
_ = program.help_option(gpa, .{
    .flags = "-e, --HELP",
    .description = "read more information",
});
```

The settings also take `.help_group`. Subcommands added later with `command` share the help option. With flags, a description or a group given, the help option is listed under the heading set with `options_group` at the moment `help_option` is called. Flags commander.js refuses give the same error and message as for `option`.

`add_help_option(gpa, option)` uses an option you construct yourself, with `create_option` or `Option.create`, as the help option. The command takes ownership of it whatever happens, as with `add_option`.

```zig
_ = program.add_help_option(gpa, try commander.Option.create(gpa, "-?, --assist", "show assistance"));
```

### .help_command(gpa, settings)

A help command is added by default if your command has subcommands. You can explicitly turn the implicit help command on or off with `enable_help_command(gpa, true)` and `enable_help_command(gpa, false)`.

You can both turn on and customise the help command by supplying the name and description:

```zig
_ = program.help_command(gpa, .{
    .name_and_args = "assist [command]",
    .description = "show assistance",
});
```

The settings also take `.help_group`. Subcommands added later with `command` share the help command. With a name, a description or a group given, the help command is listed under the heading set with `commands_group` at the moment `help_command` is called.

`add_help_command(gpa, .{ .command = assist })` uses a command you construct yourself, with `create_command` or `Command.create`, as the help command. The command takes ownership of it whatever happens, as with `add_command`. It also takes the deprecated forms `.enable` and `.settings`, described in [deprecated](deprecated.md#cmdaddhelpcommandstringbooleanundefined).

```zig
_ = program.add_help_command(gpa, .{
    .command = (try commander.Command.create(gpa, "assist")).description("show assistance"),
});
```

### Help Groups

The help by default lists options under the heading `Options:` and commands under `Commands:`. You can create your own groups
with different headings.

- The high-level way is to set the desired group heading while adding the options and commands, using `options_group` and `commands_group`.
- The low-level way is the `.help_group` setting or `help_group` function on an individual `Option`, or `help_group` on a `Command`.

Example file: [help_groups.zig](../examples/help_groups.zig)

### More configuration

The built-in help is formatted using `commander.Help`.
You can configure the help by setting data fields and function fields of a `commander.Help` with `configure_help`, the Zig form of `.configureHelp()`, or by setting the `help_factory` field, the Zig form of overriding `.createHelp()`. Subcommands copy the help configuration when they are created. `configure_help` replaces the whole configuration, as `.configureHelp()` does. To change one field, set it through `get_configure_help()`, as in `program.get_configure_help().sort_options = true;`.

Simple properties include `sort_subcommands`, `sort_options`, and `show_global_options`. You can add color using the style functions like `style_title`.

```zig
_ = program.configure_help(.{
    .sort_subcommands = true,
    .sort_options = true,
    .show_global_options = true,
    .style_title = bold_title,
});
```

For more detail and examples of changing the displayed text, color, and layout, see: [Help in Depth](help-in-depth.md). Its example files are [configure_help.zig](../examples/configure_help.zig), [help_subcommands_usage.zig](../examples/help_subcommands_usage.zig), [color_help.zig](../examples/color_help.zig), [color_help_replacement.zig](../examples/color_help_replacement.zig), [help_centered.zig](../examples/help_centered.zig) and [man_style_help.zig](../examples/man_style_help.zig).

## Custom event listeners

You can execute custom actions by listening to `command` and `option` events.

```zig
_ = program.option(gpa, "-v, --verbose", "show more output", .{});

_ = program.on(gpa, "option:verbose", .{
    .context = init.environ_map,
    .listener_fn = set_verbose_environment,
});

fn set_verbose_environment(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
    event_args: commander.EventArgs,
) anyerror!void {
    _ = gpa;
    _ = event_args;
    const environ_map: *std.process.Environ.Map = @ptrCast(@alignCast(context.?));
    var verbose: []const u8 = "false";
    if (command.get_option_value("verbose").?.boolean) {
        verbose = "true";
    }
    try environ_map.put("VERBOSE", verbose);
}
```

```console
$ program --verbose
VERBOSE=true
```

The program prints `VERBOSE` from the environment after `parse`. The listener gets the allocator, its context, the command that emitted the event (the `this` of a commander.js listener) and the event's arguments. Listeners run in the order they were added, together with the ones `add_option`, `version` and `add_help_text` add. The listener above is added after the option, so it runs after the option's value is stored.

| event name | emitted by | `event_args` |
| :-- | :-- | :-- |
| `option:<name>` | the command, for an option on the command line | `.{ .option_value = text }`, `.{ .option_value = null }` for an optional value left out, or `.none` for an option that takes no value |
| `optionEnv:<name>` | the command, for an option whose `env_value` the program set | `.{ .option_value = text }`, or `.none` for an option that takes no value |
| `command:<name>` | the parent, after the subcommand's action, or in place of it when the subcommand has none | `.{ .command = .{ .operands, .unknown } }` |
| `command:*` | the command, when it has operands, no action and no subcommand they name; the listener replaces the unknown command error and the checks of the operands and unknown options | `.{ .command = .{ .operands, .unknown } }` |
| `beforeAllHelp`, `beforeHelp`, `afterHelp`, `afterAllHelp` | help, as for `add_help_text` | `.{ .help = .{ .is_error, .command } }`; `event_args.help.write(gpa, text)` writes where the help goes |

`emit(gpa, event_name, event_args)` calls the listeners for an event and returns whether there were any. It calls the listeners the event had when `emit` started, so a listener added during the call waits for the next emit, and one removed during the call still runs. `listener_count(event_name)` returns how many there are.

The other EventEmitter methods have Zig forms too, taking the same `.{ .context, .listener_fn }` as `on`:

| EventEmitter | Zig |
| :-- | :-- |
| `.once(event, listener)` | `once(gpa, event_name, listener)`: the listener is removed before it first runs |
| `.prependListener(event, listener)` | `prepend_listener(gpa, event_name, listener)`: the listener runs before the others |
| `.off(event, listener)`, `.removeListener(event, listener)` | `off(gpa, event_name, listener)`, `remove_listener(gpa, event_name, listener)`: removes the copy added last; a listener is the same when its function and context are |
| `.removeAllListeners(event)`, `.removeAllListeners()` | `remove_all_listeners(gpa, event_name)`, `remove_all_listeners(gpa, null)` |
| `.listeners(event)` | `event_listeners(gpa, event_name)`: a slice of `commander.Listener` owned by the caller |

## Bits and pieces

### .parse() and .parseAsync()

Call `parse` with the argument list. Optionally specify where the user arguments start with `.from`:

- `.process`: default, the first entry is the program path, with user arguments after that. This is commander.js `'node'`.
- `.user`: just user arguments

commander.js also detects Electron and special node options. It also takes `'electron'`. Those do not apply to Zig.

For example:

```zig
// The process's argument list: the first entry is the program path.
_ = try program.parse(gpa, init.io, argv, .{});
// Just user supplied arguments, nothing special about the first entry.
_ = try program.parse(gpa, init.io, &.{ "--port", "80" }, .{
    .from = .user,
});
```

A command can be parsed more than once. Each parse starts from the option values the command had before its first parse.

`.parseAsync()` is left out, because actions and hooks are ordinary functions.

### Parsing Configuration

If the default parsing does not suit your needs, there are some behaviours to support other usage patterns.

By default, program options are recognised before and after subcommands. To only look for program options before subcommands, call `enable_positional_options(true)`. This lets you use
an option for a different purpose in subcommands.

Example file: [positional_options.zig](../examples/positional_options.zig)

With positional options, the `-b` is a program option in the first line and a subcommand option in the second line:

```sh
program -b subcommand
program subcommand -b
```

By default, options are recognised before and after command-arguments. To only process options that come
before the command-arguments, call `pass_through_options(gpa, true)`. This lets you pass the arguments and following options through to another program
without needing to use `--` to end the option processing.
To use pass through options in a subcommand, the program needs to enable positional options.

Example file: [pass_through_options.zig](../examples/pass_through_options.zig)

With pass through options, the `--port=80` is a program option in the first line and passed through as a command-argument in the second line:

```sh
program --port=80 arg
program arg --port=80
```

By default, the option processing shows an error for an unknown option. To have an unknown option treated as an ordinary command-argument and continue looking for options, call `allow_unknown_option(true)`. This lets you mix known and unknown options.

By default, the argument processing displays an error for more command-arguments than expected.
To suppress the error for excess arguments, call `allow_excess_arguments(true)`.

By default, a short option that takes an optional option-argument reads the rest of its argument as the value, so `-d80` gives `80` to `-d`. Call `combine_flag_and_optional_value(false)` to read `-d80` as separate short options instead.

### Global options

Options of a parent command are read on its subcommands' command lines too. Read them from the subcommand with `opts_with_globals`, which returns one map with the values of the command and its parents. The caller owns the map:

```zig
var options = try command.opts_with_globals(gpa);
defer options.deinit(gpa);
```

Example files: [global_options_added.zig](../examples/global_options_added.zig), [global_options_nested.zig](../examples/global_options_nested.zig)

### TypeScript

TypeScript and `ts-node` do not apply to Zig.

### createCommand()

`commander.Command.create(gpa, name)` makes a command on the heap, for `add_command`. It is the Zig form of the exported `createCommand()` function.

`create_command(gpa, name)` is also a function of a `Command`, and creates a new command rather than a subcommand. This gets used internally when creating subcommands using `command`, and for the help command. You may replace it to customise the new subcommand, by setting the `command_factory` field, the Zig form of overriding `createCommand()`. The function you set gets the command it was called on, and returns a command made with `Command.create`. `command_factory` is a field of the command, so the function sets it on each command it makes for their subcommands to be made the same way, as a commander.js subclass returns the subclass. `option_factory`, `argument_factory` and `help_factory` do the same for `create_option`, `create_argument` and `create_help`. Example file: [custom_command_class.zig](../examples/custom_command_class.zig).

```zig
fn create_command_with_trace(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    parent: *commander.Command,
    name: []const u8,
) commander.DefinitionError!*commander.Command {
    _ = context;
    const command = try commander.Command.create(gpa, name);
    errdefer command.destroy(gpa);

    command.command_factory = parent.command_factory;
    _ = command.option(gpa, "-t, --trace", "display extra information when run command", .{});
    try command.check_definition();
    return command;
}

program.command_factory = .{
    .create_fn = create_command_with_trace,
};
```

### Node options such as `--harmony`

Node options do not apply to Zig.

### Debugging stand-alone executable subcommands

Stand-alone executable subcommands are not supported, so this does not apply.

### npm run-script

`npm run-script` does not apply to Zig.

### Display error

This routine is available to invoke the Commander error handling for your own error conditions. (See also the next section about exit handling.)

As well as the error message, you can optionally specify the `.exit_code` (used with `std.process.exit()`) and `.custom_code` (used with `CommanderError`). `report_error` ends the process. With an exit override it returns the override's error, for the action to return.

Example file: [display_error.zig](../examples/display_error.zig)

```zig
return command.report_error(gpa, "Password must be longer than four characters", .{});
return command.report_error(gpa, "Custom processing has failed", .{
    .exit_code = 2,
    .custom_code = "my.custom.error",
});
```

### Override exit and output handling

By default, Commander calls `std.process.exit()` when it detects errors, or after displaying the help or version. You can override this behaviour with `exit_override` and optionally supply a callback. The default override makes `parse` return `error.CommanderError`, the Zig form of throwing a `CommanderError`, and sets `exit_error` on the program.

The override callback, a `commander.ExitCallback`, is passed a `commander.CommanderError` with the properties:
- `exit_code`: number
- `code`: a `commander.ErrorCode`; `commander.code_text(code)` returns the commander.js string, such as `commander.unknownOption`
- `message`: string
- `custom_code`: the `.custom_code` given to `report_error`, or null

Commander expects the callback to terminate the normal program flow by returning an error, and will call `std.process.exit()` if the callback returns without one. The normal display of error messages or version or help is not affected by the override, which is called after the display.

```zig
_ = program.exit_override(null);

if (program.parse(gpa, init.io, argv, .{})) |_| {} else |err| switch (err) {
    error.CommanderError => {
        // custom processing, with the reason in program.exit_error...
    },
    else => return err,
}
```

Like an action, the callback takes a `context` pointer for the data it reads. Subcommands created with `command` copy the override, as they copy the output settings.

By default, Commander is configured for a command-line application and writes to stdout and stderr, through the writers you give it.
You can modify this behaviour for custom applications with `configure_output`, which takes a `commander.OutputConfiguration` and is the Zig form of `.configureOutput()`. In addition, you can modify the display of error messages. `configure_output` replaces the whole configuration, where commander.js merges the properties it is given. To change one field, set it through `get_configure_output()`, as in `program.get_configure_output().err = &err_writer.interface;`.

Example file: [configure_output.zig](../examples/configure_output.zig)

```zig
fn write_error_in_red(
    context: ?*anyopaque,
    message: []const u8,
    writer: *std.Io.Writer,
) std.Io.Writer.Error!void {
    _ = context;
    // Add ANSI escape codes to display text in red.
    try writer.print("\x1b[31m{s}\x1b[0m", .{message});
}

_ = program.configure_output(.{
    // Visibly override write routines as example!
    // Both writers write to stdout, with "[OUT] " or "[ERR] " before each piece of output.
    .out = &out_writer.interface,
    .err = &err_writer.interface,
    // Highlight errors in color.
    .output_error = .{
        .write_fn = write_error_in_red,
    },
});
```

The other function fields are `get_out_help_width` and `get_err_help_width`, which return the width help wraps to, and `strip_color`, which removes colour codes from help written to an output without colour. Each holds the commander.js default, a public `commander.default_...` function, until you replace it. The default width is the terminal's column count, which `commander.read_terminal_output(init.io, &program.output)` reads, with whether each output is a terminal.

The `color` field says when help shows colour: `.never` (the default), `.always`, or `.when_terminal`, which gives colour only to an output that is a terminal. It stands in for commander.js `getOutHasColors` and `getErrHasColors`. The library reads no environment, so the program sets it, for example from `NO_COLOR`, `FORCE_COLOR` and `CLICOLOR_FORCE`, or from a `--color` option. [output_color.zig](../examples/output_color.zig) decides it from the environment as commander.js and Node do.

### Additional documentation

There is more information available about:

- [deprecated](deprecated.md) features of commander.js and their Zig form
- [Help in Depth](help-in-depth.md) configuring help output
- [options taking varying arguments](options-in-depth.md)
- [parsing life cycle and hooks](parsing-and-hooks.md)
- [Release Policy](release-policy.md)
- [terminology](terminology.md) used in these docs
- [faithfulness](faithfulness.md): how closely the port follows commander.js, how its API maps to Zig and what it does not support
- [upgrading](upgrading.md) the port to a later commander.js commit
- [development](development.md) of the port: its layout, tests and coverage
- [this guide](guide.md), from "Declaring _program_ variable" onward
- [examples](../examples/), a runnable program for each feature; the [README](../README.md) quick start uses [split.zig](../examples/split.zig) and [string_util.zig](../examples/string_util.zig)

## Support

The port needs Zig 0.16.0 or later, the `minimum_zig_version` in [build.zig.zon](../build.zig.zon).

It follows commander.js at the commit recorded in [upgrading.md](upgrading.md).
