//
// Options limited to a set of values. Help lists the choices, and a value that is not one of them
// is an error. It shows the `choices` option setting from the "More configuration" section of the
// commander.js README. Output lines longer than this file allows are wrapped below; the program
// prints each on one line.
//
//   $ options_choices --help
//   Usage: options_choices [options]
//
//   Options:
//     -d, --drink <size>   drink cup size (choices: "small", "medium", "large")
//     --log-level <level>  how much to log (choices: "info", "warning", "error",
//                          default: "info")
//     -h, --help           display help for command
//
//   $ options_choices --drink medium
//   drink: medium
//   log level: info
//
//   $ options_choices --log-level=error
//   drink: none
//   log level: error
//
//   $ options_choices --drink huge
//   error: option '-d, --drink <size>' argument 'huge' is invalid. Allowed choices are small,
//   medium, large.
//
//   $ options_choices --log-level=debug
//   error: option '--log-level <level>' argument 'debug' is invalid. Allowed choices are info,
//   warning, error.
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options with their choices, parses the command line and prints the values. Exits
// with the code commander chose when the parse stops for help or an error.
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
        .option(gpa, "-d, --drink <size>", "drink cup size", .{
            .choices = &.{ "small", "medium", "large" },
        })
        .option(gpa, "--log-level <level>", "how much to log", .{
            .choices = &.{ "info", "warning", "error" },
            .default = .{
                .string = "info",
            },
        });

    _ = try program.parse(gpa, init.io, argv, .{});

    var drink: []const u8 = "none";
    if (program.get_option_value("drink")) |drink_value| {
        drink = drink_value.string;
    }

    //
    // The default makes sure the log level always has a value.
    //
    const log_level = program.get_option_value("logLevel").?;
    assert(log_level == .string);
    const stdout = &stdout_writer.interface;
    try stdout.print("drink: {s}\n", .{drink});
    try stdout.print("log level: {s}\n", .{log_level.string});
    try stdout.flush();
}

test {
    _ = @import("options_choices.test.zig");
}
