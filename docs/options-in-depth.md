<!-- omit from toc -->
# Options in Depth

The [user guide](guide.md) covers declaring and using options. Mostly parsing will work the way you and your users expect. This page covers some special cases and subtle issues in depth.

- [Options taking varying numbers of option-arguments](#options-taking-varying-numbers-of-option-arguments)
  - [Parsing ambiguity](#parsing-ambiguity)
    - [Alternative: Make `--` part of your syntax](#alternative-make----part-of-your-syntax)
    - [Alternative: Put options last](#alternative-put-options-last)
    - [Alternative: Use options instead of command-arguments](#alternative-use-options-instead-of-command-arguments)
- [Combining short options and options taking arguments](#combining-short-options-and-options-taking-arguments)
- [Negative numbers](#negative-numbers)
- [Option values from several places](#option-values-from-several-places)

## Options taking varying numbers of option-arguments

Certain options take a varying number of arguments:

```zig
_ = program
    .option(gpa, "-c, --compress [percentage]", "", .{}) // 0 or 1
    .option(gpa, "--preprocess <file...>", "", .{}) // 1 or more
    .option(gpa, "--test [name...]", "", .{}); // 0 or more
```

This section uses examples with options taking 0 or 1 arguments, but the discussions also apply to variadic options taking more arguments.

For information about terms used in this document see: [terminology](./terminology.md)

### Parsing ambiguity

There is a potential downside to be aware of. If a command has both command-arguments and options with varying option-arguments, this introduces a parsing ambiguity which may affect the user of your program. Commander looks for option-arguments first, but the user may intend the argument following the option as a command or command-argument.

```zig
var program: commander.Command = .{
    .output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    },
};
defer program.deinit(gpa);

_ = program
    .name("cook")
    .argument(gpa, "[technique]", "", .{})
    .option(gpa, "-i, --ingredient [ingredient]", "add cheese or given ingredient", .{})
    .action(.{
        .action_fn = cook_action,
    });

_ = try program.parse(gpa, argv, .{});

// ...

fn cook_action(gpa: std.mem.Allocator, context: ?*anyopaque, command: *commander.Command) anyerror!void {
    _ = gpa;
    _ = context;
    const writer = command.output.out.?;
    var technique: []const u8 = "(none)";
    if (command.processed_args.items[0]) |value| {
        technique = value.string;
    }
    try writer.print("technique: {s}\n", .{technique});
    var ingredient: []const u8 = "(none)";
    if (command.get_option_value("ingredient")) |value| {
        ingredient = switch (value) {
            .boolean => "cheese",
            .string => |text| text,
            else => unreachable,
        };
    }
    try writer.print("ingredient: {s}\n", .{ingredient});
    try writer.flush();
}
```

```sh
$ cook scrambled
technique: scrambled
ingredient: (none)

$ cook -i
technique: (none)
ingredient: cheese

$ cook -i egg
technique: (none)
ingredient: egg

$ cook -i scrambled  # oops
technique: (none)
ingredient: scrambled
```

The explicit way to resolve this is use `--` to indicate the end of the options and option-arguments:

```sh
$ cook -i -- scrambled
technique: scrambled
ingredient: cheese
```

If you want to avoid your users needing to learn when to use `--`, there are a few approaches you could take.

#### Alternative: Make `--` part of your syntax

Rather than trying to teach your users what `--` does, you could make it part of your syntax.

```zig
_ = program.usage("[options] -- [technique]");
```

```sh
$ cook --help
Usage: cook [options] -- [technique]

Options:
  -i, --ingredient [ingredient]  add cheese or given ingredient
  -h, --help                     display help for command

$ cook -- scrambled
technique: scrambled
ingredient: (none)

$ cook -i -- scrambled
technique: scrambled
ingredient: cheese
```

#### Alternative: Put options last

Commander follows the GNU convention for parsing and allows options before or after the command-arguments, or intermingled. So by putting the options last, the command-arguments do not get confused with the option-arguments.

```zig
_ = program.usage("[technique] [options]");
```

```sh
$ cook --help
Usage: cook [technique] [options]

Options:
  -i, --ingredient [ingredient]  add cheese or given ingredient
  -h, --help                     display help for command

$ cook scrambled -i
technique: scrambled
ingredient: cheese
```

#### Alternative: Use options instead of command-arguments

This is a bit more radical, but completely avoids the parsing ambiguity!

```zig
_ = program
    .name("cook")
    .option(gpa, "-t, --technique <technique>", "cooking technique", .{})
    .option(gpa, "-i, --ingredient [ingredient]", "add cheese or given ingredient", .{})
    .action(.{
        .action_fn = cook_action,
    });

// ...

fn cook_action(gpa: std.mem.Allocator, context: ?*anyopaque, command: *commander.Command) anyerror!void {
    _ = gpa;
    _ = context;
    const writer = command.output.out.?;
    var technique: []const u8 = "(none)";
    if (command.get_option_value("technique")) |value| {
        technique = value.string;
    }
    try writer.print("technique: {s}\n", .{technique});
    // ...ingredient printed as above...
}
```

```sh
$ cook -i -t scrambled
technique: scrambled
ingredient: cheese
```

## Combining short options and options taking arguments

Multiple boolean short options can be combined after a single `-`, like `ls -al`. You can also include just a single short option which might take a value, as any following characters will be taken as the value.

This means that you can not combine short options which may take an argument.

```zig
var program: commander.Command = .{
    .output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    },
};
defer program.deinit(gpa);

_ = program
    .name("collect")
    .option(gpa, "-o, --other [count]", "other serving(s)", .{})
    .option(gpa, "-v, --vegan [count]", "vegan serving(s)", .{})
    .option(gpa, "-l, --halal [count]", "halal serving(s)", .{});

_ = try program.parse(gpa, argv, .{});

const stdout = &stdout_writer.interface;
const names = [_][]const u8{ "other", "vegan", "halal" };
for (names) |name| {
    if (program.get_option_value(name)) |value| {
        switch (value) {
            .boolean => try stdout.print("{s} servings: true\n", .{name}),
            .string => |text| try stdout.print("{s} servings: {s}\n", .{ name, text }),
            else => unreachable,
        }
    }
}
try stdout.flush();
```

```sh
$ collect -o 3
other servings: 3
$ collect -o3
other servings: 3
$ collect -l -v
vegan servings: true
halal servings: true
$ collect -lv  # oops
halal servings: v
```

If you wish to use options taking varying arguments as boolean options, you need to specify them separately.

```console
$ collect -o -v -l
other servings: true
vegan servings: true
halal servings: true
```

## Negative numbers

A word starting with a dash is usually an option. A negative number such as `-5` or `-1.5e3` is taken as a value instead in these places:

- as the option-argument of an option with an optional value, or as a value of a variadic option;
- as a command-argument of a command that has no subcommands.

An option with a required value takes the next word whatever it is. When the command or one of its parent commands declares a short flag that is a digit, such as `-1`, every negative number is read as an option instead, so the user gives a negative command-argument after `--`.

```sh
$ cook -5
technique: -5
ingredient: (none)

$ cook -i -1.5e3
technique: (none)
ingredient: -1.5e3
```

## Option values from several places

An option's value can come from several places. A later one in this list replaces the earlier ones:

1. the default given when the option was declared (source `.default`);
2. a value the program set with `set_option_value_with_source(..., .config)` before the parse (source `.config`);
3. the environment variable named by `.env` (source `.env`), when it is set and the option was not given on the command line;
4. the command line (source `.cli`).

A value from `.implies` (source `.implied`) is set only when the implied option has no value, or only a default or implied value.

`get_option_value_source` returns where a value came from, for example to decide whether to read a setting from a configuration file:

```zig
if (program.get_option_value_source("port")) |source| {
    if (source == .default) {
        // load the port from the configuration file
    }
}
```
