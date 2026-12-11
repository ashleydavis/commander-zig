//
// Nested subcommands, added two ways: with `command`, and with `add_command` for a command made
// separately, as another module could. It is the Zig port of the commander.js example
// nestedCommands.js.
//
//   $ nested_commands brew tea
//   brew tea
//
//   $ nested_commands heat jug
//   heat jug
//
//   $ nested_commands brew
//   Usage: nested_commands brew [options] [command]
//
//   Options:
//     -h, --help      display help for command
//
//   Commands:
//     tea
//     coffee
//     help [command]  display help for command
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `brew` and `heat` subcommands with theirs, parses the command line and runs the
// chosen one. Exits with the code commander chose when the parse stops for help or an error.
//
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

    //
    // Nested commands added with `command`.
    //
    const brew = program.command(gpa, "brew", .{});
    _ = brew.command(gpa, "tea", .{}).action(.{
        .action_fn = print_command_path_action,
    });
    _ = brew.command(gpa, "coffee", .{}).action(.{
        .action_fn = print_command_path_action,
    });

    //
    // A nested command made separately and added with `add_command`, which takes ownership of it
    // even when it cannot add it.
    //
    _ = program.add_command(gpa, try create_heat_command(gpa, program.output), .{});

    _ = try program.parse(gpa, argv, .{});
}

//
// Makes the `heat` command with its `jug` and `pot` subcommands, writing to `output`. A command
// made on its own keeps its own settings when added, so it takes the program's output here, before
// its subcommands copy it. Returns the command owned by the caller, or the first error of its
// declaration after freeing it.
//
pub fn create_heat_command(
    gpa: std.mem.Allocator,
    output: commander.OutputConfiguration,
) commander.DefinitionError!*commander.Command {
    assert(output.out != null);
    assert(output.err != null);
    const heat_command = try commander.Command.create(gpa, "heat");
    errdefer heat_command.destroy(gpa);

    heat_command.output = output;
    _ = heat_command.command(gpa, "jug", .{}).action(.{
        .action_fn = print_command_path_action,
    });
    _ = heat_command.command(gpa, "pot", .{}).action(.{
        .action_fn = print_command_path_action,
    });
    try heat_command.check_definition();
    return heat_command;
}

//
// Prints the name of the parent command and of the command that ran, such as `brew tea`.
//
pub fn print_command_path_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    try writer.print("{s} {s}\n", .{ command.parent.?.get_name(), command.get_name() });
    try writer.flush();
}

test {
    _ = @import("nested_commands.test.zig");
}
