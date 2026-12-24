//
// A required option: it must be given on the command line, or have a default. It is the Zig port
// of the commander.js example options-required.js.
//
//   $ options_required
//   error: required option '-c, --cheese <type>' not specified
//
//   $ options_required --cheese blue
//   Cheese type: blue
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the option, parses the command line and prints the cheese. Exits with the code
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
    _ = program.required_option(gpa, "-c, --cheese <type>", "pizza must have cheese", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    //
    // The parse fails when the required option has no value, so it has one here.
    //
    const cheese = program.get_option_value("cheese").?;
    assert(cheese == .string);
    const stdout = &stdout_writer.interface;
    try stdout.print("Cheese type: {s}\n", .{cheese.string});
    try stdout.flush();
}

test {
    _ = @import("options_required.test.zig");
}
