//
// Other names for a subcommand. A command can have several aliases; help shows only the first.
// It is the Zig port of the commander.js example alias.cjs.
//
//   $ alias --help
//   Usage: alias [options] [command]
//
//   Options:
//     -h, --help        display help for command
//
//   Commands:
//     exec|ex <script>
//     print|p <file>
//     help [command]    display help for command
//
//   $ alias exec script
//   execute: script
//
//   $ alias ex script
//   execute: script
//
//   $ alias print file
//   print: file
//
//   $ alias pr file
//   print: file
//
//   $ alias show file
//   print: file
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `exec` and `print` subcommands with their aliases, parses the command line and
// runs the chosen one. Exits with the code commander chose when the parse stops for help or an
// error.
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

    _ = program.command(gpa, "exec", .{})
        .argument(gpa, "<script>", "", .{})
        .alias(gpa, "ex")
        .action(.{
            .action_fn = exec_action,
        });

    _ = program.command(gpa, "print", .{})
        .argument(gpa, "<file>", "", .{})
        //
        // Several aliases are unusual but allowed: add them one at a time or several at once.
        //
        .alias(gpa, "p")
        .alias(gpa, "pr")
        .aliases(gpa, &.{ "display", "show" })
        .action(.{
            .action_fn = print_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `exec`: prints the script it would execute.
//
pub fn exec_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    const writer = command.output.out.?;
    try writer.print("execute: {s}\n", .{command.processed_args.items[0].?.string});
    try writer.flush();
}

//
// Runs `print`: prints the file it would print.
//
pub fn print_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    const writer = command.output.out.?;
    try writer.print("print: {s}\n", .{command.processed_args.items[0].?.string});
    try writer.flush();
}

test {
    _ = @import("alias.test.zig");
}
