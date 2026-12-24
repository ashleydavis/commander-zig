//
// A version option with its own flags and description. It is the Zig port of the commander.js
// example custom-version.
//
//   $ custom_version -v
//   0.0.1
//
//   $ custom_version --VERSION
//   0.0.1
//
//   $ custom_version --help
//   Usage: custom_version [options]
//
//   Options:
//     -v, --VERSION            new version message
//     -s, --sessions           add session support
//     -t, --template <engine>  specify template engine (default: "jade")
//     -h, --help               display help for command
//

const std = @import("std");
const commander = @import("commander");

//
// Declares the version option and the other options, then parses the command line. Exits with
// the code commander chose when the parse stops for help, the version or an error.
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
        .version(gpa, "0.0.1", .{
            .flags = "-v, --VERSION",
            .description = "new version message",
        })
        .option(gpa, "-s, --sessions", "add session support", .{})
        .option(gpa, "-t, --template <engine>", "specify template engine", .{
            .default = .{
                .string = "jade",
            },
        });

    _ = try program.parse(gpa, init.io, argv, .{});
}

test {
    _ = @import("custom_version.test.zig");
}
