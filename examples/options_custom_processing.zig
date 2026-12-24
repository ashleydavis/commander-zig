//
// Custom processing of option values: parsers that convert the text to a number, count how often
// a flag is given, collect repeated values and split a list. It is the Zig port of the
// commander.js example options-custom-processing.js.
//
//   $ options_custom_processing -f 1e2
//   float: 100
//
//   $ options_custom_processing --integer 2
//   integer: 2
//
//   $ options_custom_processing --integer x
//   error: option '-i, --integer <number>' argument 'x' is invalid. Not a number.
//
//   $ options_custom_processing -f 2.5kg --integer 12abc
//   float: 2.5
//   integer: 12
//
//   $ options_custom_processing -v -v -v
//   verbosity: 3
//
//   $ options_custom_processing -c a -c b -c c
//   [ 'a', 'b', 'c' ]
//
//   $ options_custom_processing --list x,y,z
//   [ 'x', 'y', 'z' ]
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options with their parsers, parses the command line and prints the values that
// were given. Exits with the code commander chose when the parse stops for help or an error.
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
        .option(gpa, "-f, --float <number>", "float argument", .{
            .parser = commander.parsers.float,
        })
        .option(gpa, "-i, --integer <number>", "integer argument", .{
            .parser = .{
                .parse_fn = my_parse_int,
            },
        })
        .option(gpa, "-v, --verbose", "verbosity that can be increased", .{
            .parser = .{
                .parse_fn = increase_verbosity,
            },
            .default = .{
                .integer = 0,
            },
        })
        .option(gpa, "-c, --collect <value>", "repeatable value", .{
            .parser = .{
                .parse_fn = collect,
            },
            .default = .{
                .list = &.{},
            },
        })
        .option(gpa, "-l, --list <items>", "comma separated list", .{
            .parser = .{
                .parse_fn = split_comma_separated_list,
            },
        });

    _ = try program.parse(gpa, init.io, argv, .{});

    const stdout = &stdout_writer.interface;
    if (program.get_option_value("float")) |float| {
        try stdout.writeAll("float: ");
        try commander.write_value_text(stdout, float);
        try stdout.writeByte('\n');
    }
    if (program.get_option_value("integer")) |integer| {
        try stdout.writeAll("integer: ");
        try commander.write_value_text(stdout, integer);
        try stdout.writeByte('\n');
    }
    const verbose = program.get_option_value("verbose").?;
    if (verbose.integer > 0) {
        try stdout.print("verbosity: {d}\n", .{verbose.integer});
    }
    const collected = program.get_option_value("collect").?;
    if (collected.list.len > 0) {
        try write_js_strings(stdout, collected.list);
    }
    if (program.get_option_value("list")) |list| {
        try write_js_strings(stdout, list.list);
    }
    try stdout.flush();
}

//
// Parses a whole number as the commander.js example's `myParseInt` does: `parseInt(value, 10)`,
// rejecting text with no number with "Not a number.".
//
pub fn my_parse_int(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    assert(context == null);
    const parsed = try commander.parsers.integer.parse_fn(gpa, null, input);
    if (parsed == .float) {
        if (std.math.isNan(parsed.float)) {
            return input.diagnostic.reject(gpa, "Not a number.", .{});
        }
    }
    return parsed;
}

//
// Parses `-v`: returns the previous verbosity plus one, so each `-v` raises it. The option takes
// no value, so the input has no text.
//
pub fn increase_verbosity(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    _ = gpa;
    assert(context == null);
    assert(input.value == null);
    return .{
        .integer = input.previous.?.integer + 1,
    };
}

//
// Parses `-c`: returns the previous values with this one added, so a repeated option collects
// every value. Returns a list owned by the caller.
//
pub fn collect(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    assert(context == null);
    assert(input.previous != null);
    return commander.append_value(gpa, input.previous, .{
        .string = input.value.?,
    });
}

//
// Parses `-l`: returns the text split at each comma. Returns a list owned by the caller; its
// strings point into the text.
//
pub fn split_comma_separated_list(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    assert(context == null);
    const text = input.value.?;
    const items = try gpa.alloc(commander.Value, std.mem.count(u8, text, ",") + 1);
    var pieces = std.mem.splitScalar(u8, text, ',');
    var index: usize = 0;
    while (pieces.next()) |piece| {
        items[index] = .{
            .string = piece,
        };
        index += 1;
    }
    assert(index == items.len);
    return .{
        .list = items,
    };
}

//
// Writes a list of string values the way `console.log` shows a JavaScript array of strings, such
// as `[ 'a', 'b' ]`, and ends the line.
//
pub fn write_js_strings(
    writer: *std.Io.Writer,
    items: []const commander.Value,
) std.Io.Writer.Error!void {
    assert(items.len > 0);
    try writer.writeAll("[ ");
    for (items, 0..) |item, index| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try writer.print("'{s}'", .{item.string});
    }
    try writer.writeAll(" ]\n");
}

test {
    _ = @import("options_custom_processing.test.zig");
}
