//
// The less common command-argument settings: choices, and a default described in words. It is
// the Zig port of the commander.js example arguments-extra.js. Output lines longer than this file
// allows are wrapped below; the program prints each on one line.
//
//   $ arguments_extra --help
//   Usage: arguments_extra [options] <drink-size> [timeout]
//
//   Arguments:
//     drink-size  drink cup size (choices: "small", "medium", "large")
//     timeout     timeout in seconds (default: one minute)
//
//   Options:
//     -h, --help  display help for command
//
//   $ arguments_extra huge
//   error: command-argument value 'huge' is invalid for argument 'drink-size'. Allowed choices
//   are small, medium, large.
//
//   $ arguments_extra small
//   Drink size: small
//   Timeout (s): 60
//
//   $ arguments_extra medium 30
//   Drink size: medium
//   Timeout (s): 30
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the arguments, parses the command line and runs the action. Exits with the code
// commander chose when the parse stops for help or an error.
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
        .argument(gpa, "<drink-size>", "drink cup size", .{
            .choices = &.{ "small", "medium", "large" },
        })
        .argument(gpa, "[timeout]", "timeout in seconds", .{
            .default = .{
                .integer = 60,
            },
            .default_description = "one minute",
        })
        .action(.{
            .action_fn = drink_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Prints the drink size and the timeout. The timeout is the text given, or the default number.
//
pub fn drink_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 2);

    const drink_size = command.processed_args.items[0].?.string;
    const writer = command.output.out.?;
    try writer.print("Drink size: {s}\n", .{drink_size});
    switch (command.processed_args.items[1].?) {
        .integer => |timeout| {
            try writer.print("Timeout (s): {d}\n", .{timeout});
        },
        .string => |timeout| {
            try writer.print("Timeout (s): {s}\n", .{timeout});
        },
        else => unreachable,
    }
    try writer.flush();
}

test {
    _ = @import("arguments_extra.test.zig");
}
