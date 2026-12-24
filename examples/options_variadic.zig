//
// Variadic options, which take every following argument that is not an option. It is the Zig
// port of the commander.js example options-variadic.js.
//
//   $ options_variadic -n 1 2 3 --letter a b c
//   Options:  { number: [ '1', '2', '3' ], letter: [ 'a', 'b', 'c' ] }
//   Remaining arguments:  []
//
//   $ options_variadic --letter=A -n80 operand
//   Options:  { letter: [ 'A' ], number: [ '80' ] }
//   Remaining arguments:  [ 'operand' ]
//
//   $ options_variadic --letter -n 1 -n 2 3 -- operand
//   Options:  { letter: true, number: [ '1', '2', '3' ] }
//   Remaining arguments:  [ 'operand' ]
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options and an optional argument, parses the command line and prints the option
// values and the remaining arguments. Exits with the code commander chose when the parse stops for
// help or an error.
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
        .option(gpa, "-n, --number <value...>", "specify numbers", .{})
        .option(gpa, "-l, --letter [value...]", "specify letters", .{})
        .argument(gpa, "[operand]", "", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    try stdout.writeAll("Options:  ");
    try write_js_options(stdout, program.opts());
    try stdout.writeAll("\nRemaining arguments:  ");
    try write_js_strings(stdout, program.args.items);
    try stdout.writeByte('\n');
    try stdout.flush();
}

//
// Writes the option values the way `console.log` shows the object commander.js `opts()` returns,
// such as `{ letter: true, number: [ '1', '2' ] }`, so the output matches the commander.js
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

//
// Writes a list of strings the way `console.log` shows a JavaScript array of strings, such as
// `[ 'operand' ]`, or `[]` when it is empty.
//
pub fn write_js_strings(
    writer: *std.Io.Writer,
    items: []const []const u8,
) std.Io.Writer.Error!void {
    if (items.len == 0) {
        return writer.writeAll("[]");
    }
    try writer.writeAll("[ ");
    for (items, 0..) |item, index| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("'{s}'", .{item});
    }
    try writer.writeAll(" ]");
}

test {
    _ = @import("options_variadic.test.zig");
}
