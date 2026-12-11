//
// Tests for arg_parser.zig.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const ArgParserInput = arg_parser_module.ArgParserInput;
const Diagnostic = arg_parser_module.Diagnostic;
const Value = value_module.Value;

//
// Goal: a rejection records its formatted message and returns `error.InvalidArgument`, and a
// second rejection replaces the first.
// Method: reject with a format and arguments, read the message back, reject again and read it.
//
test "Diagnostic.reject records the message" {
    const gpa = std.testing.allocator;
    var diagnostic: Diagnostic = .{};
    defer diagnostic.deinit(gpa);

    try std.testing.expectEqualStrings("", diagnostic.message());

    const rejection = diagnostic.reject(gpa, "Value {s} is not one of {d} choices.", .{ "x", 3 });
    try std.testing.expectEqual(error.InvalidArgument, rejection);
    try std.testing.expectEqualStrings("Value x is not one of 3 choices.", diagnostic.message());

    const second = diagnostic.reject(gpa, "Again.", .{});
    try std.testing.expectEqual(error.InvalidArgument, second);
    try std.testing.expectEqualStrings("Again.", diagnostic.message());
}

//
// Goal: a message of any length is kept whole, as commander.js keeps the message of an
// `InvalidArgumentError`.
// Method: reject with a message of a thousand bytes and compare it.
//
test "Diagnostic.reject keeps a long message whole" {
    const gpa = std.testing.allocator;
    var diagnostic: Diagnostic = .{};
    defer diagnostic.deinit(gpa);

    const long_text = "y" ** 1000;
    const rejection = diagnostic.reject(gpa, "{s}", .{long_text});
    try std.testing.expectEqual(error.InvalidArgument, rejection);
    try std.testing.expectEqualStrings(long_text, diagnostic.message());
}

//
// Goal: a rejection whose message cannot be allocated returns `error.OutOfMemory` and leaks
// nothing.
// Method: run `reject` under `checkAllAllocationFailures`.
//
test "Diagnostic.reject reports a failed allocation" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, reject_twice, .{});
}

//
// Rejects twice with `gpa`, for the allocation failure test, and checks the last message.
//
fn reject_twice(gpa: Allocator) !void {
    var diagnostic: Diagnostic = .{};
    defer diagnostic.deinit(gpa);

    const first = diagnostic.reject(gpa, "First {d}.", .{1});
    if (first == error.OutOfMemory) {
        return error.OutOfMemory;
    }
    const second = diagnostic.reject(gpa, "Second {d}.", .{2});
    if (second == error.OutOfMemory) {
        return error.OutOfMemory;
    }
    try std.testing.expectEqualStrings("Second 2.", diagnostic.message());
}

//
// Parses `text` with `parser` and a fresh diagnostic.
//
fn parse_text(parser: arg_parser_module.ArgParser, text: ?[]const u8) !Value {
    const gpa = std.testing.allocator;
    var diagnostic: Diagnostic = .{};
    defer diagnostic.deinit(gpa);

    return arg_parser_module.call_parser(gpa, parser, .{
        .value = text,
        .previous = null,
        .diagnostic = &diagnostic,
    });
}

//
// Parses each case's text, the first of the pair, with `parser` and checks the result is written
// as node writes `parseInt(text, 10)` or `parseFloat(text)`, the second of the pair. A missing
// value is checked too: it gives NaN, as `parseInt(undefined)` and `parseFloat(undefined)` do.
//
fn expect_numbers(parser: arg_parser_module.ArgParser, cases: []const [2][]const u8) !void {
    for (cases) |number_case| {
        try expect_number(parser, number_case[0], number_case[1]);
    }
    try expect_number(parser, null, "NaN");
}

//
// Parses `text` with `parser` and checks the result is written as `expected`.
//
fn expect_number(
    parser: arg_parser_module.ArgParser,
    text: ?[]const u8,
    expected: []const u8,
) !void {
    const result = try parse_text(parser, text);
    var buffer: [64]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try value_module.write_value_text(&writer, result);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

//
// Goal: the integer parser gives what `parseInt(text, 10)` gives: it skips JavaScript
// whitespace, reads a sign and the longest run of digits, and gives NaN when there are none.
// Method: parse each text node was given (see the expected values, taken from node) and write
// the result as `String()` writes it.
//
test "integer parses as parseInt does" {
    try expect_numbers(arg_parser_module.integer, &.{
        .{ "8080", "8080" },
        .{ "-12", "-12" },
        .{ "+5", "5" },
        .{ "  42abc", "42" },
        .{ "\u{a0}12", "12" },
        .{ "12abc", "12" },
        .{ "abc", "NaN" },
        .{ "", "NaN" },
        .{ "1.5", "1" },
        .{ "0x10", "0" },
        .{ "9007199254740993", "9007199254740992" },
        .{ "99999999999999999999", "100000000000000000000" },
        .{ "\u{3000}-7", "-7" },
        .{ "- 5", "NaN" },
        .{ "\u{2028} 3", "3" },
        .{ "1" ** 400, "Infinity" },
        .{ "-" ++ "1" ** 400, "-Infinity" },
    });
}

//
// Goal: the integer parser returns `.integer` for a whole number a double holds exactly, and
// `.float` for negative zero and for larger numbers, as the JavaScript number it follows is a
// double.
// Method: parse "-12", "-0", 2^53 and 2^53 + 3, which a double rounds to 2^53 + 4, and check the
// kind of each result.
//
test "integer returns a float where a double has rounded or signed zero" {
    const parser = arg_parser_module.integer;
    try std.testing.expectEqual(@as(i64, -12), (try parse_text(parser, "-12")).integer);
    const negative_zero = (try parse_text(parser, "-0")).float;
    try std.testing.expect(negative_zero == 0);
    try std.testing.expect(std.math.signbit(negative_zero));
    const exact_limit = try parse_text(parser, "9007199254740992");
    try std.testing.expectEqual(@as(i64, 9007199254740992), exact_limit.integer);
    const rounded = try parse_text(parser, "9007199254740995");
    try std.testing.expectEqual(@as(f64, 9007199254740996), rounded.float);
}

//
// Goal: the float parser gives what `parseFloat(text)` gives: it skips JavaScript whitespace and
// reads the longest decimal number or `Infinity`, and gives NaN when there is none.
// Method: parse each text node was given (see the expected values, taken from node) and write
// the result as `String()` writes it.
//
test "float parses as parseFloat does" {
    try expect_numbers(arg_parser_module.float, &.{
        .{ "1.5", "1.5" },
        .{ "20", "20" },
        .{ "-2.5e-2", "-0.025" },
        .{ "1e2", "100" },
        .{ "  .5x", "0.5" },
        .{ "1.", "1" },
        .{ "1e", "1" },
        .{ "1e+", "1" },
        .{ "1E-3", "0.001" },
        .{ "-Infinityx", "-Infinity" },
        .{ "Infinity", "Infinity" },
        .{ "abc", "NaN" },
        .{ "", "NaN" },
        .{ "nan", "NaN" },
        .{ "1.2.3", "1.2" },
        .{ "+.5e3", "500" },
        .{ ".", "NaN" },
        .{ "1e400", "Infinity" },
        .{ "\u{feff}7e-7", "7e-7" },
    });
    const negative_zero = (try parse_text(arg_parser_module.float, "-0")).float;
    try std.testing.expect(std.math.signbit(negative_zero));
}

//
// Goal: the helpers the parsers read text with stop where JavaScript stops.
// Method: find the end of whitespace, digits and exponents in texts that end early and late.
//
test "js_whitespace_end, digits_end and exponent_end find the end of each part" {
    try std.testing.expectEqual(@as(usize, 0), arg_parser_module.js_whitespace_end("x"));
    try std.testing.expectEqual(@as(usize, 2), arg_parser_module.js_whitespace_end(" \t"));
    try std.testing.expectEqual(@as(usize, 4), arg_parser_module.js_whitespace_end(" \u{3000}1"));
    try std.testing.expectEqual(@as(usize, 3), arg_parser_module.digits_end("a12b", 1));
    try std.testing.expectEqual(@as(usize, 4), arg_parser_module.digits_end("a12b", 4));
    try std.testing.expectEqual(@as(usize, 1), arg_parser_module.exponent_end("1", 1));
    try std.testing.expectEqual(@as(usize, 1), arg_parser_module.exponent_end("1x", 1));
    try std.testing.expectEqual(@as(usize, 1), arg_parser_module.exponent_end("1e-", 1));
    try std.testing.expectEqual(@as(usize, 4), arg_parser_module.exponent_end("1E+5", 1));
}

//
// The choices a test parser accepts, passed to it as its context.
//
const allowed_sizes = [_][]const u8{ "small", "large" };

//
// A custom parser that reads its allowed values from its context and collects accepted values
// into a list with `append_value`, the way a program writes a parser for a variadic option.
//
fn parse_size(gpa: Allocator, context: ?*const anyopaque, input: ArgParserInput) anyerror!Value {
    const sizes: *const [allowed_sizes.len][]const u8 = @ptrCast(@alignCast(context.?));
    const text = input.value.?;
    for (sizes) |size| {
        if (std.mem.eql(u8, size, text)) {
            return value_module.append_value(gpa, input.previous, .{
                .string = text,
            });
        }
    }
    return input.diagnostic.reject(gpa, "Size {s} is unknown.", .{text});
}

//
// Goal: `call_parser` passes the parser its context and input and returns its result or its
// rejection.
// Method: call a parser that reads its context, once with an accepted value and a previous list
// and once with a rejected value.
//
test "call_parser passes the context and input to the parser" {
    const gpa = std.testing.allocator;
    const parser: arg_parser_module.ArgParser = .{
        .context = &allowed_sizes,
        .parse_fn = parse_size,
    };

    var first_diagnostic: Diagnostic = .{};
    defer first_diagnostic.deinit(gpa);

    const first = try arg_parser_module.call_parser(gpa, parser, .{
        .value = "small",
        .previous = null,
        .diagnostic = &first_diagnostic,
    });
    defer value_module.free_value(gpa, first);

    var second_diagnostic: Diagnostic = .{};
    defer second_diagnostic.deinit(gpa);

    const second = try arg_parser_module.call_parser(gpa, parser, .{
        .value = "large",
        .previous = first,
        .diagnostic = &second_diagnostic,
    });
    defer value_module.free_value(gpa, second);

    try std.testing.expectEqual(@as(usize, 2), second.list.len);
    try std.testing.expectEqualStrings("small", second.list[0].string);
    try std.testing.expectEqualStrings("large", second.list[1].string);

    var rejected_diagnostic: Diagnostic = .{};
    defer rejected_diagnostic.deinit(gpa);

    const rejected = arg_parser_module.call_parser(gpa, parser, .{
        .value = "huge",
        .previous = null,
        .diagnostic = &rejected_diagnostic,
    });
    try std.testing.expectError(error.InvalidArgument, rejected);
    try std.testing.expectEqualStrings("Size huge is unknown.", rejected_diagnostic.message());
}
