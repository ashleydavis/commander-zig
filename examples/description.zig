//
// A description of the program, which help shows below the usage line. With no arguments the
// program shows its help. It is the Zig port of the commander.js example description.
//
//   $ description -h
//   Usage: description [options]
//
//   Application simple description
//
//   Options:
//     -V, --version  output the version number
//     -f, --foo      enable some foo
//     -b, --bar      enable some bar
//     -B, --baz      enable some baz
//     -h, --help     display help for command
//

const std = @import("std");
const commander = @import("commander");

//
// Declares the version, description and options, then parses the command line. Shows the help
// when the command line has no arguments. Exits with the code commander chose when the parse
// stops for help or an error.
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
        .version(gpa, "0.0.1", .{})
        .description("Application simple description")
        .option(gpa, "-f, --foo", "enable some foo", .{})
        .option(gpa, "-b, --bar", "enable some bar", .{})
        .option(gpa, "-B, --baz", "enable some baz", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    if (program.args.items.len == 0) {
        return program.help(gpa, .{});
    }
}

test {
    _ = @import("description.test.zig");
}
