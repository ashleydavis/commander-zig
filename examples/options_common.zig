//
// The two most used option types: a boolean option, and an option that takes its value from the
// next argument. It is the Zig port of the commander.js example options-common.js.
//
//   $ options_common -p
//   error: option '-p, --pizza-type <type>' argument missing
//
//   $ options_common -d -s -p vegetarian
//   { debug: true, small: true, pizzaType: 'vegetarian' }
//   pizza details:
//   - small pizza size
//   - vegetarian
//
//   $ options_common --pizza-type=cheese
//   pizza details:
//   - cheese
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options, parses the command line and prints the pizza details. Exits with the code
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
        .option(gpa, "-d, --debug", "output extra debugging", .{})
        .option(gpa, "-s, --small", "small pizza size", .{})
        .option(gpa, "-p, --pizza-type <type>", "flavour of pizza", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    if (program.get_option_value("debug") != null) {
        try write_js_options(stdout, program.opts());
        try stdout.writeByte('\n');
    }
    try stdout.writeAll("pizza details:\n");
    if (program.get_option_value("small") != null) {
        try stdout.writeAll("- small pizza size\n");
    }
    if (program.get_option_value("pizzaType")) |pizza_type| {
        try stdout.print("- {s}\n", .{pizza_type.string});
    }
    try stdout.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ debug: true, pizzaType: 'vegetarian' }`, so the output matches the commander.js
// example.
//
pub fn write_js_options(
    writer: *std.Io.Writer,
    values: *const commander.OptionValueMap,
) std.Io.Writer.Error!void {
    if (values.count() == 0) {
        return writer.writeAll("{}");
    }
    try writer.writeAll("{ ");
    var iterator = values.iterator();
    var index: usize = 0;
    while (iterator.next()) |entry| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("{s}: ", .{entry.key_ptr.*});
        try write_js_value(writer, entry.value_ptr.*);
        index += 1;
    }
    try writer.writeAll(" }");
    assert(index == values.count());
}

//
// Writes one value the way `console.log` shows a JavaScript value: text in single quotes, numbers
// and booleans as they are, and lists as `[ 'a', 'b' ]`.
//
pub fn write_js_value(writer: *std.Io.Writer, value: commander.Value) std.Io.Writer.Error!void {
    switch (value) {
        .boolean => |boolean| {
            if (boolean) {
                try writer.writeAll("true");
            } else {
                try writer.writeAll("false");
            }
        },
        .string => |text| {
            try writer.print("'{s}'", .{text});
        },
        .integer => |integer| {
            try writer.print("{d}", .{integer});
        },
        .float => |float| {
            try writer.print("{d}", .{float});
        },
        .list => |items| {
            if (items.len == 0) {
                return writer.writeAll("[]");
            }
            try writer.writeAll("[ ");
            for (items, 0..) |item, index| {
                if (index > 0) {
                    try writer.writeAll(", ");
                }
                try write_js_value(writer, item);
            }
            try writer.writeAll(" ]");
        },
    }
}

test {
    _ = @import("options_common.test.zig");
}
