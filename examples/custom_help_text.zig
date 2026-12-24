//
// Extra text added after the built-in help. It is the Zig port of the commander.js example
// custom-help, which the commander.js README uses for its "Custom help" section.
//
//   $ custom_help_text --help
//   Usage: custom_help_text [options]
//
//   Options:
//     -f, --foo   enable some foo
//     -h, --help  display help for command
//
//
//   Example call:
//     $ custom_help_text --help
//

const std = @import("std");
const commander = @import("commander");

//
// Declares the option and the extra help text, then parses the command line. Exits with the code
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
    _ = program.option(gpa, "-f, --foo", "enable some foo", .{});

    _ = program.add_help_text(gpa, .after, .{
        .text = "\n\nExample call:\n  $ custom_help_text --help",
    });

    _ = try program.parse(gpa, init.io, argv, .{});
}

test {
    _ = @import("custom_help_text.test.zig");
}
