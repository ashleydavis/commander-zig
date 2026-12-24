//
// A pizza order: a boolean option, an option with a default and its negated form. It is the Zig
// port of the commander.js example pizza.
//
//   $ pizza --help
//   Usage: pizza [options]
//
//   An application for pizza ordering
//
//   Options:
//     -p, --peppers        Add peppers
//     -c, --cheese <type>  Add the specified type of cheese (default: "marble")
//     -C, --no-cheese      You do not want any cheese
//     -h, --help           display help for command
//
//   $ pizza --peppers --cheese=blue
//   you ordered a pizza with:
//     - peppers
//     - blue cheese
//
//   $ pizza --no-cheese
//   you ordered a pizza with:
//     - no cheese
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options, parses the command line and prints the order. Exits with the code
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
        .description("An application for pizza ordering")
        .option(gpa, "-p, --peppers", "Add peppers", .{})
        .option(gpa, "-c, --cheese <type>", "Add the specified type of cheese", .{
            .default = .{
                .string = "marble",
            },
        })
        .option(gpa, "-C, --no-cheese", "You do not want any cheese", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    try stdout.writeAll("you ordered a pizza with:\n");
    if (program.get_option_value("peppers") != null) {
        try stdout.writeAll("  - peppers\n");
    }

    //
    // The default makes `cheese` a type of cheese, which `--no-cheese` replaces with false.
    //
    var cheese: []const u8 = "no";
    const cheese_value = program.get_option_value("cheese").?;
    if (cheese_value == .string) {
        cheese = cheese_value.string;
    } else {
        assert(!cheese_value.boolean);
    }
    try stdout.print("  - {s} cheese\n", .{cheese});
    try stdout.flush();
}

test {
    _ = @import("pizza.test.zig");
}
