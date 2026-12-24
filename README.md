# commander

The complete solution for Zig command-line interfaces: a port of [commander.js](https://github.com/tj/commander.js), the complete solution for node.js command-line interfaces.
It keeps the commander.js behaviour, help layout and error messages, so its docs follow the commander.js README section by section, changed only where Zig differs.

For information about terms used in this document see: [terminology](docs/terminology.md)

## Installation

Add the library to your project's `build.zig.zon` from git, locked to a commit:

```sh
zig fetch --save git+https://github.com/<owner>/<repo>#<commit>
```

Then import its module in your `build.zig`:

```zig
const commander_dependency = b.dependency("commander", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("commander", commander_dependency.module("commander"));
```

The library needs Zig 0.16.0 or later.

## Quick Start

You write code to describe your command line interface.
Commander looks after parsing the arguments into options and command-arguments,
displays usage errors for problems and implements a help system.

Commander is strict and displays an error for unrecognised options.
The two most used option types are a boolean option and an option which takes its value from the following argument.

Example file: [split.zig](examples/split.zig)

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
    _ = program
        .option(gpa, "--first", "", .{})
        .option(gpa, "-s, --separator <char>", "", .{})
        .argument(gpa, "<string>", "", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    var limit: ?usize = null;
    if (program.get_option_value("first") != null) {
        limit = 1;
    }
    var separator: ?[]const u8 = null;
    if (program.get_option_value("separator")) |separator_value| {
        separator = separator_value.string;
    }
    const stdout = &stdout_writer.interface;
    try print_split(stdout, program.args.items[0], separator, limit);
    try stdout.flush();
}

// ...print_split, which prints the substrings as a JavaScript array, is in the example file...
```

```console
$ split -s - --fits a-b-c
error: unknown option '--fits'
(Did you mean --first?)
$ split -s - --first a-b-c
[ 'a' ]
```

The output writers, `deinit` and the `try` on `parse` appear in every program. [Declaring _program_ variable](docs/guide.md#declaring-program-variable) explains them.

Here is a more complete program using a subcommand and with descriptions for the help. In a multi-command program, you have an action handler for each command.

Example file: [string_util.zig](examples/string_util.zig)

```zig
    // ...writers and program as in split.zig...
    _ = program
        .name("string-util")
        .description("CLI to some JavaScript string utilities")
        .version(gpa, "0.8.0", .{});

    _ = program.command(gpa, "split", .{})
        .description("Split a string into substrings and display as an array.")
        .argument(gpa, "<string>", "string to split", .{})
        .option(gpa, "--first", "display just the first substring", .{})
        .option(gpa, "-s, --separator <char>", "separator character", .{
            .default = .{
                .string = ",",
            },
        })
        .action(split_action);

    _ = try program.parse(gpa, init.io, argv, .{});
}

pub fn split_action(
    gpa: std.mem.Allocator,
    io: std.Io,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    _ = io;
    const text = command.processed_args.items[0].?.string;
    const separator = command.get_option_value("separator").?.string;
    var limit: ?usize = null;
    if (command.get_option_value("first")) |first| {
        if (first.boolean) {
            limit = 1;
        }
    }
    const writer = command.output.out.?;
    try print_split(writer, text, separator, limit);
    try writer.flush();
}
```

```console
$ string_util help split
Usage: string-util split [options] <string>

Split a string into substrings and display as an array.

Arguments:
  string                  string to split

Options:
  --first                 display just the first substring
  -s, --separator <char>  separator character (default: ",")
  -h, --help              display help for command

$ string_util split --separator=- a-b-c
[ 'a', 'b', 'c' ]
```

More samples can be found in the [examples](examples/) directory. `zig build examples` builds them into `zig-out/bin`. `zig build run-example-<name> -- <arguments>` builds one and runs it, for example `zig build run-example-split -- --separator=, a,b,c`.

## Documentation

- [User guide](docs/guide.md): every feature, from "Declaring _program_ variable" to the end of the commander.js README.
- [Faithfulness](docs/faithfulness.md): how closely this port follows commander.js, how its API maps to Zig and what it does not support.
- [Options in depth](docs/options-in-depth.md): options taking varying arguments.
- [Help in depth](docs/help-in-depth.md): configuring help output.
- [Parsing and hooks](docs/parsing-and-hooks.md): the parsing life cycle and hooks.
- [Terminology](docs/terminology.md): the terms these docs use.
- [Deprecated](docs/deprecated.md): the features commander.js deprecates and their Zig form, where the port has one.
- [Release policy](docs/release-policy.md): how this port is versioned.
- [Migrating from another commander port](docs/migrating.md): moving a program from a hand-written port or a commander.js translation onto this library.
- [Upgrading from commander.js](docs/upgrading.md): the commander.js commit this port follows and how to bring in later changes.
- [Development](docs/development.md): the layout of the repository, running the tests and measuring coverage.
- [Coverage](docs/coverage.md): measuring coverage with kcov and the 100% check.
- [Examples](examples/): a runnable program for each feature.

## Testing

```sh
zig build test
```

Coverage, which fails below 100% of the lines of `src/`, `examples/` and `tools/` (needs [kcov](https://github.com/SimonKagstrom/kcov); see [docs/coverage.md](docs/coverage.md)):

```sh
zig build test -Dcoverage=tmp/coverage
```

## License

MIT, as commander.js. See [LICENSE](LICENSE).
