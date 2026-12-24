# Migrating from another commander port

This guide moves a Zig command-line program onto this library from another commander port: a hand-written copy of commander inside the program, or a program translated from commander.js. It covers the parts of a migration that change the program's shape. [Faithfulness](faithfulness.md) maps each commander.js method to its Zig name, and the [user guide](guide.md) explains each feature.

For information about terms used in this document see: [terminology](terminology.md)

- [Add the dependency](#add-the-dependency)
- [Replace the old port in one change](#replace-the-old-port-in-one-change)
- [Build each command in its own function](#build-each-command-in-its-own-function)
- [Write the actions](#write-the-actions)
- [Pass state in, instead of storing it](#pass-state-in-instead-of-storing-it)
- [Give every command its output](#give-every-command-its-output)
- [Decide the exit code in one place](#decide-the-exit-code-in-one-place)
- [Test the commands](#test-the-commands)
- [Check the output against the old port](#check-the-output-against-the-old-port)

## Add the dependency

While the program and this library change together, take the library from a checkout beside the program, so each change to the library is picked up on the next build:

```zig
.dependencies = .{
    .commander = .{ .path = "../commander" },
},
```

Once the library is settled, lock it to a commit instead, as the [README](../README.md#installation) shows with `zig fetch --save`. In both cases, `build.zig` imports the `commander` module into every module that uses it: the program, and its test module when the tests build commands.

## Replace the old port in one change

Point every use of the old port at this library in the same change, then stop building the old port. Two parsers side by side give two help layouts and two sets of error messages, and a test that passes against one says nothing about the other.

The old port's names usually follow commander.js in camelCase. This library uses snake case, so `addCommand` becomes `add_command`, `exitOverride` becomes `exit_override` and `getOptionValue` becomes `get_option_value`. [Faithfulness](faithfulness.md) has the full mapping.

## Build each command in its own function

Give each command a function that builds it and returns it, named after the command, such as `deploy_command`. The program's main function then reads as a list of its commands:

```zig
pub fn deploy_command(gpa: std.mem.Allocator) !*commander.Command {
    const command = try commander.Command.create(gpa, "deploy");
    _ = command
        .description("Deploy the current build.")
        .option(gpa, "--dry-run", "show what would change", .{})
        .action(deploy_action);
    return command;
}

// ...in main...
_ = program.add_command(gpa, try deploy_command(gpa), .{});
```

`add_command` takes ownership of the subcommand, so the program's `deinit` frees it, and the subcommand is freed straight away when `add_command` refuses it.

## Write the actions

Every action has one signature:

```zig
pub fn deploy_action(gpa: std.mem.Allocator, io: std.Io, command: *commander.Command) anyerror!void
```

The action gets the allocator and the I/O given to `parse`, and the command that matched. It reads its options with `command.get_option_value`, its command-arguments from `command.processed_args.items`, and its writers from `command.output`.

A Zig function is declared inside a container, so an action written where the command is built sits inside an anonymous struct, and `.action` takes the function from it:

```zig
pub fn deploy_command(gpa: std.mem.Allocator) !*commander.Command {
    const deploy = try commander.Command.create(gpa, "deploy");
    _ = deploy.action(struct {
        pub fn run(action_gpa: std.mem.Allocator, io: std.Io, command: *commander.Command) anyerror!void {
            // ...the action's work...
        }
    }.run);
    return deploy;
}
```

Zig refuses a parameter or local that shadows a name from the function around it, so the action's parameters need names the builder does not use, such as `action_gpa` above.

Choose one form for the whole program. Inline actions keep each command's definition and behaviour together. Named actions can be called from a test without parsing a command line.

## Pass state in, instead of storing it

Many ports hand each action a context pointer: a struct holding the allocator, the I/O, the working directory and whatever else the program set up. This library's actions take the allocator, the I/O and the command, and nothing else. Move each field of the old context somewhere that is passed, never into a global variable or a stored copy:

| What the old context held | Where it comes from in the action |
| --- | --- |
| The allocator | The `gpa` parameter. |
| The I/O | The `io` parameter. |
| The output and error writers | `command.output.out` and `command.output.err`. |
| The working directory | `std.process.currentPathAlloc(io, gpa)`, freed by the action. |
| Facts fixed at build time, such as the platform name | A function the action calls, reading `builtin`. |
| A value from the command line | `command.get_option_value` or `command.processed_args`. |

Keep the action thin: it reads the command line, then calls a plain function that takes every value it needs as a parameter. A test calls that function directly with its own allocator, I/O and writers, and the action stays too small to need a test of its own.

## Give every command its output

Each command holds its own `commander.OutputConfiguration`. A subcommand made with `command` copies its parent's, but a subcommand made separately and attached with `add_command` keeps its own, as in commander.js. Set the output on every command once they are all attached, by walking the tree:

```zig
pub fn configure_commands(command: *commander.Command, output: commander.OutputConfiguration) void {
    command.output = output;
    _ = command.exit_override(null);
    for (command.commands.items) |subcommand| {
        configure_commands(subcommand, output);
    }
}
```

Call `commander.read_terminal_output(io, &output)` before handing the configuration out, so help wraps to the terminal's width. Set `output.color` to say when help shows colour: `.never`, `.always`, or `.when_terminal`. The library reads no environment, so the program decides it, for example from `NO_COLOR` or a `--color` option.

## Decide the exit code in one place

By default the library ends the process after an error, the help or the version. Call `exit_override(null)` on every command, as `configure_commands` above does, and `parse` returns `error.CommanderError` instead, with the reason in `exit_error`. An error an action returns also comes back from `parse`. The main function then turns every outcome into an exit code itself:

```zig
if (program.parse(gpa, init.io, argv, .{})) |_| {} else |err| switch (err) {
    error.CommanderError => return program.exit_error.?.exit_code,
    else => return err,
}
```

The help and the version also return `error.CommanderError`, with an exit code of 0.

## Test the commands

A test builds the program with the same functions `main` uses, gives every command writers it can read back, and parses a list of the user's arguments:

```zig
var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
defer out.deinit();

var program: commander.Command = .{};
defer program.deinit(std.testing.allocator);

_ = program.add_command(std.testing.allocator, try deploy_command(std.testing.allocator), .{});
configure_commands(&program, .{ .out = &out.writer, .err = &out.writer });

_ = try program.parse(std.testing.allocator, std.testing.io, &.{ "deploy", "--dry-run" }, .{ .from = .user });
```

`std.testing.allocator` fails the test when anything parsed or printed is left allocated. `std.testing.io` is the I/O the test runner provides.

## Check the output against the old port

This library writes the commander.js help layout and error messages word for word, so the program's help and usage errors read as commander.js writes them, whatever the old port wrote. Run the program's end-to-end tests after the switch. For each expected output that changes, check the new text against what commander.js prints for the same command line, then update the test.
