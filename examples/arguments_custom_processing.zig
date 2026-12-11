//
// Custom processing of command-arguments: a parser that converts the text to a whole number, and
// one that sums the values of a variadic argument using the previous result. It is the Zig port of
// the commander.js example arguments-custom-processing.js.
//
//   $ arguments_custom_processing add --help
//   Usage: arguments_custom_processing add [options] <first> [second]
//
//   Arguments:
//     first       integer argument
//     second      integer argument (default: 1000)
//
//   Options:
//     -h, --help  display help for command
//
//   $ arguments_custom_processing add 2
//   2 + 1000 = 1002
//
//   $ arguments_custom_processing add 12 56
//   12 + 56 = 68
//
//   $ arguments_custom_processing sum 1 2 3
//   sum is 6
//
//   $ arguments_custom_processing add 1.5 2x
//   1 + 2 = 3
//
//   $ arguments_custom_processing sum silly
//   error: command-argument value 'silly' is invalid for argument 'value'. Not a number.
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the `add` and `sum` subcommands, parses the command line and runs the chosen one.
// Exits with the code commander chose when the parse stops for help or an error.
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

    _ = program.command(gpa, "add", .{})
        .argument(gpa, "<first>", "integer argument", .{
            .parser = .{
                .parse_fn = my_parse_int,
            },
        })
        .argument(gpa, "[second]", "integer argument", .{
            .parser = .{
                .parse_fn = my_parse_int,
            },
            .default = .{
                .integer = 1000,
            },
        })
        .action(.{
            .action_fn = add_action,
        });

    //
    // The parser of a variadic argument gets the result for the values before it, starting from
    // the default.
    //
    _ = program.command(gpa, "sum", .{})
        .argument(gpa, "<value...>", "values to be summed", .{
            .parser = .{
                .parse_fn = add_to_sum,
            },
            .default = .{
                .integer = 0,
            },
        })
        .action(.{
            .action_fn = sum_action,
        });

    _ = try program.parse(gpa, argv, .{});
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
// Returns a parsed number as the double JavaScript holds it, so sums round as they do in
// commander.js programs.
//
pub fn number_of(value: commander.Value) f64 {
    switch (value) {
        .integer => |integer| {
            return @floatFromInt(integer);
        },
        .float => |float| {
            return float;
        },
        else => {
            unreachable;
        },
    }
}

//
// Parses one value of `sum` as the example's `mySum` does: returns the sum so far plus the value
// parsed with `my_parse_int`.
//
pub fn add_to_sum(
    gpa: std.mem.Allocator,
    context: ?*const anyopaque,
    input: commander.ArgParserInput,
) anyerror!commander.Value {
    assert(context == null);
    const parsed = try my_parse_int(gpa, null, input);
    return .{
        .float = number_of(input.previous.?) + number_of(parsed),
    };
}

//
// Runs `add`: prints the sum of the two whole numbers.
//
pub fn add_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 2);

    const first = number_of(command.processed_args.items[0].?);
    const second = number_of(command.processed_args.items[1].?);
    const writer = command.output.out.?;
    try commander.write_number_text(writer, first);
    try writer.writeAll(" + ");
    try commander.write_number_text(writer, second);
    try writer.writeAll(" = ");
    try commander.write_number_text(writer, first + second);
    try writer.writeByte('\n');
    try writer.flush();
}

//
// Runs `sum`: prints the total the parser worked out.
//
pub fn sum_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 1);

    const total = command.processed_args.items[0].?;
    const writer = command.output.out.?;
    try writer.writeAll("sum is ");
    try commander.write_value_text(writer, total);
    try writer.writeByte('\n');
    try writer.flush();
}

test {
    _ = @import("arguments_custom_processing.test.zig");
}
