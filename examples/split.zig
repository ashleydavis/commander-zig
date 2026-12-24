//
// The smallest useful program: a boolean option, an option that takes a value and one
// command-argument, read after the parse instead of in an action. It is the Zig port of the
// commander.js example split.js, the first example in the commander.js README Quick Start.
//
//   $ split -s - --fits a-b-c
//   error: unknown option '--fits'
//   (Did you mean --first?)
//
//   $ split -s - --first a-b-c
//   [ 'a' ]
//
//   $ split --separator=, a,b,c
//   [ 'a', 'b', 'c' ]
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the options and the argument, parses the command line, then prints the argument split
// on the separator. Exits with the code commander chose when the parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    //
    // The commander.js example uses the `program` the package exports.
    //
    const program = &commander.program;
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };
    _ = program
        .option(gpa, "--first", "", .{})
        .option(gpa, "-s, --separator <char>", "", .{})
        .argument(gpa, "<string>", "", .{});

    _ = try program.parse(gpa, init.io, argv, .{});

    assert(program.args.items.len == 1);
    var limit: ?usize = null;
    if (program.get_option_value("first") != null) {
        limit = 1;
    }
    var separator: ?[]const u8 = null;
    if (program.get_option_value("separator")) |separator_value| {
        separator = separator_value.string;
    }
    const stdout = &stdout_writer.interface;
    try print_split(stdout, program.args.items[0], separator, limit);
    try stdout.flush();
}

//
// Prints the substrings of `text` between each `separator` as a JavaScript array, the way
// `console.log` shows the result of `String.split`, so the output matches the commander.js
// example. A null separator keeps `text` whole and an empty one splits it into single characters.
// `limit` stops after that many substrings when set.
//
pub fn print_split(
    writer: *std.Io.Writer,
    text: []const u8,
    separator: ?[]const u8,
    limit: ?usize,
) std.Io.Writer.Error!void {
    var count: usize = 0;
    const count_max = limit orelse std.math.maxInt(usize);
    try writer.writeByte('[');
    if (separator) |separator_text| {
        if (separator_text.len == 0) {
            for (0..text.len) |index| {
                if (count == count_max) {
                    break;
                }
                try write_list_item(writer, text[index .. index + 1], count);
                count += 1;
            }
        } else {
            var pieces = std.mem.splitSequence(u8, text, separator_text);
            while (pieces.next()) |piece| {
                if (count == count_max) {
                    break;
                }
                try write_list_item(writer, piece, count);
                count += 1;
            }
        }
    } else {
        if (count_max > 0) {
            try write_list_item(writer, text, count);
            count += 1;
        }
    }
    if (count > 0) {
        try writer.writeByte(' ');
    }
    try writer.writeAll("]\n");
    assert(count <= count_max);
}

//
// Writes one string of a JavaScript array as `console.log` shows it: quoted, and after a comma
// unless it is the first, whose position `index` gives.
//
pub fn write_list_item(
    writer: *std.Io.Writer,
    item: []const u8,
    index: usize,
) std.Io.Writer.Error!void {
    if (index > 0) {
        try writer.writeByte(',');
    }
    try writer.print(" '{s}'", .{item});
}

test {
    _ = @import("split.test.zig");
}
