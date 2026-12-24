//
// An option that works as a flag but may also take a value, declared with square brackets. It is
// the Zig port of the commander.js example options-boolean-or-value.js.
//
//   $ options_boolean_or_value
//   no cheese
//
//   $ options_boolean_or_value --cheese
//   add cheese
//
//   $ options_boolean_or_value --cheese mozzarella
//   add cheese type mozzarella
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the option, parses the command line and prints what was asked for. Exits with the code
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
    _ = program.option(gpa, "-c, --cheese [type]", "Add cheese with optional type", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    if (program.get_option_value("cheese")) |cheese| {
        switch (cheese) {
            .string => |cheese_type| {
                try stdout.print("add cheese type {s}\n", .{cheese_type});
            },
            else => {
                //
                // Given without a value, the option is true.
                //
                assert(cheese == .boolean);
                assert(cheese.boolean);
                try stdout.writeAll("add cheese\n");
            },
        }
    } else {
        try stdout.writeAll("no cheese\n");
    }
    try stdout.flush();
}

test {
    _ = @import("options_boolean_or_value.test.zig");
}
