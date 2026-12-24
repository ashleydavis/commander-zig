//
// An option with a default value, used when the option is not given. It is the Zig port of the
// commander.js example options-defaults.js.
//
//   $ options_defaults
//   cheese: blue
//
//   $ options_defaults --cheese stilton
//   cheese: stilton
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
    _ = program.option(gpa, "-c, --cheese <type>", "Add the specified type of cheese", .{
        .default = .{
            .string = "blue",
        },
    });

    _ = try program.parse(gpa, init.io, argv, .{});

    //
    // The default makes sure the option always has a value.
    //
    const cheese = program.get_option_value("cheese").?;
    assert(cheese == .string);
    const stdout = &stdout_writer.interface;
    try stdout.print("cheese: {s}\n", .{cheese.string});
    try stdout.flush();
}

test {
    _ = @import("options_defaults.test.zig");
}
