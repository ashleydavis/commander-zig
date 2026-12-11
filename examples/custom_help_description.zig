//
// A help option with its own flags and description. Subcommands made afterwards use the same help
// option. It is the Zig port of the commander.js example custom-help-description.
//
//   $ custom_help_description -c
//   Usage: custom_help_description [options] [command]
//
//   Options:
//     -s, --sessions           add session support
//     -t, --template <engine>  specify template engine (default: "jade")
//     -c, --HELP               custom help message
//
//   Commands:
//     child [options]
//     help [command]           display help for command
//
//   $ custom_help_description child --HELP
//   Usage: custom_help_description child [options]
//
//   Options:
//     --gender    specific gender of child
//     -c, --HELP  custom help message
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the help option, the options and the `child` subcommand, then parses the command line.
// Exits with the code commander chose when the parse stops for help or an error.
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
    _ = program
        .help_option(gpa, .{
            .flags = "-c, --HELP",
            .description = "custom help message",
        })
        .option(gpa, "-s, --sessions", "add session support", .{})
        .option(gpa, "-t, --template <engine>", "specify template engine", .{
            .default = .{
                .string = "jade",
            },
        });

    _ = program.command(gpa, "child", .{})
        .option(gpa, "--gender", "specific gender of child", .{})
        .action(.{
            .action_fn = child_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Runs `child`: prints a line to show it ran.
//
pub fn child_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 0);

    const writer = command.output.out.?;
    try writer.writeAll("Childsubcommand...\n");
    try writer.flush();
}

test {
    _ = @import("custom_help_description.test.zig");
}
