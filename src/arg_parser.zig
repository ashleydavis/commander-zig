//
// Defines custom processing of option-arguments and command-arguments: the parser callback a
// program attaches with `.parser`, the diagnostic a parser fills in to reject a value, and the
// Zig forms of `parseInt` and `parseFloat`, the parsers commander.js programs pass most. It is the
// Zig form of commander.js `argParser()` and `InvalidArgumentError`.
//

const std = @import("std");
const terminal_text_module = @import("terminal_text.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const Value = value_module.Value;
const assert = std.debug.assert;

//
// Collects the reason a parser rejected a value. A parser writes the reason with `reject` and
// returns the error it gives; the command then reports
// `error: option '--port <number>' argument 'abc' is invalid. Not a number.`, as commander.js
// does when a parser throws `InvalidArgumentError`. The command that makes a diagnostic frees it
// with `deinit`.
//
pub const Diagnostic = struct {
    //
    // The message, or null before `reject`. Owned by the diagnostic.
    //
    text: ?[]u8 = null,

    //
    // Records the rejection message, formatted with `gpa`, and returns `error.InvalidArgument`
    // for the parser to return. A message of any length is kept whole, as commander.js keeps
    // the message of an `InvalidArgumentError`. Returns `error.OutOfMemory` when the message
    // cannot be allocated.
    //
    pub fn reject(
        diagnostic: *Diagnostic,
        gpa: Allocator,
        comptime format: []const u8,
        arguments: anytype,
    ) error{ InvalidArgument, OutOfMemory } {
        const text = try std.fmt.allocPrint(gpa, format, arguments);
        if (diagnostic.text) |previous_text| {
            gpa.free(previous_text);
        }
        diagnostic.text = text;
        assert(diagnostic.text != null);
        return error.InvalidArgument;
    }

    //
    // Returns the message written by `reject`, borrowed from the diagnostic, or an empty string
    // when the value was not rejected.
    //
    pub fn message(diagnostic: *const Diagnostic) []const u8 {
        return diagnostic.text orelse "";
    }

    //
    // Frees the message.
    //
    pub fn deinit(diagnostic: *Diagnostic, gpa: Allocator) void {
        if (diagnostic.text) |text| {
            gpa.free(text);
        }
        diagnostic.* = undefined;
    }
};

//
// What the command passes to a parser for one value.
//
pub const ArgParserInput = struct {
    //
    // The text from the command line or environment. It is null for an option that takes no
    // value, such as a counter like `-v`, and for an optional value that was left out.
    //
    value: ?[]const u8,

    //
    // The value stored before this one: the default, or the result of the previous call for a
    // repeated or variadic option. It is borrowed; return a new value rather than changing it.
    //
    previous: ?Value,

    //
    // Where to record why the value was rejected.
    //
    diagnostic: *Diagnostic,
};

//
// A custom parser: a function and the context it reads. The returned value is owned by the
// command that called it. Return a list only when it was allocated with `gpa`, for example with
// `append_value`. Return `diagnostic.reject(gpa, ...)` to reject the value; any other error stops
// the parse and is returned from `parse`.
//
pub const ArgParser = struct {
    //
    // Data the parser reads, such as a table of allowed values. Null when the parser needs none.
    //
    context: ?*const anyopaque = null,

    //
    // The function that converts the text to a value.
    //
    parse_fn: *const fn (
        gpa: Allocator,
        context: ?*const anyopaque,
        input: ArgParserInput,
    ) anyerror!Value,
};

//
// Calls `parser` on one input. The command uses it so every parser runs the same way.
//
pub fn call_parser(gpa: Allocator, parser: ArgParser, input: ArgParserInput) anyerror!Value {
    assert(input.diagnostic.text == null);
    return parser.parse_fn(gpa, parser.context, input);
}

//
// Parses text as `parseInt(value, 10)` does, the parser commander.js programs pass for a whole
// number: leading whitespace is skipped, a sign is read, then the longest run of digits. Text
// with no digits there, and a missing value, give NaN. It is the Zig form of passing `parseInt`.
//
pub const integer: ArgParser = .{
    .parse_fn = parse_integer,
};

//
// The function behind `integer`. JavaScript numbers are doubles, so the result is `.integer` when
// the double `parseInt` returns holds a whole number Zig can store exactly (at most 2^53 from
// zero), and `.float` otherwise: NaN, negative zero, and numbers too large for a double to hold
// every digit, which are rounded as `parseInt` rounds them.
//
pub fn parse_integer(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: ArgParserInput,
) anyerror!Value {
    _ = gpa;
    assert(context == null);
    const text = input.value orelse {
        return .{
            .float = std.math.nan(f64),
        };
    };
    var index = js_whitespace_end(text);
    var is_negative = false;
    if (index < text.len) {
        if (text[index] == '-') {
            is_negative = true;
            index += 1;
        } else {
            if (text[index] == '+') {
                index += 1;
            }
        }
    }
    const digits_start = index;
    index = digits_end(text, index);
    if (index == digits_start) {
        return .{
            .float = std.math.nan(f64),
        };
    }

    //
    // The digits alone always parse; a run too long for a double gives infinity, as in
    // JavaScript.
    //
    const magnitude = std.fmt.parseFloat(f64, text[digits_start..index]) catch unreachable;
    assert(magnitude >= 0);
    if (magnitude > max_exact_integer) {
        if (is_negative) {
            return .{
                .float = -magnitude,
            };
        }
        return .{
            .float = magnitude,
        };
    }
    const whole: i64 = @intFromFloat(magnitude);
    if (is_negative) {
        if (whole == 0) {
            return .{
                .float = -0.0,
            };
        }
        return .{
            .integer = -whole,
        };
    }
    return .{
        .integer = whole,
    };
}

//
// The largest whole number a double holds together with every smaller one: 2^53, the
// `Number.MAX_SAFE_INTEGER` of JavaScript plus one. `parse_integer` returns larger numbers as
// floats, because the double `parseInt` returns has already rounded them.
//
pub const max_exact_integer: f64 = 9007199254740992;

comptime {
    assert(max_exact_integer == std.math.pow(f64, 2, 53));
}

//
// Parses text as `parseFloat(value)` does: leading whitespace is skipped, then the longest
// prefix that is a decimal number, such as `-1.5e3` from `-1.5e3px`, or `Infinity` with an
// optional sign. Text with no number there, and a missing value, give NaN. It is the Zig form of
// passing `parseFloat` to commander.js.
//
pub const float: ArgParser = .{
    .parse_fn = parse_float,
};

//
// The function behind `float`. The result is always `.float`, as `parseFloat` returns a double.
//
pub fn parse_float(
    gpa: Allocator,
    context: ?*const anyopaque,
    input: ArgParserInput,
) anyerror!Value {
    _ = gpa;
    assert(context == null);
    const text = input.value orelse {
        return .{
            .float = std.math.nan(f64),
        };
    };
    const number_start = js_whitespace_end(text);
    var index = number_start;
    var is_negative = false;
    if (index < text.len) {
        if (text[index] == '-') {
            is_negative = true;
            index += 1;
        } else {
            if (text[index] == '+') {
                index += 1;
            }
        }
    }
    if (std.mem.startsWith(u8, text[index..], "Infinity")) {
        if (is_negative) {
            return .{
                .float = -std.math.inf(f64),
            };
        }
        return .{
            .float = std.math.inf(f64),
        };
    }

    const integer_start = index;
    index = digits_end(text, index);
    var digit_count = index - integer_start;
    if (index < text.len) {
        if (text[index] == '.') {
            const fraction_start = index + 1;
            const fraction_end = digits_end(text, fraction_start);
            if (digit_count + (fraction_end - fraction_start) > 0) {
                digit_count += fraction_end - fraction_start;
                index = fraction_end;
            }
        }
    }
    if (digit_count == 0) {
        return .{
            .float = std.math.nan(f64),
        };
    }
    index = exponent_end(text, index);

    //
    // The prefix found is a decimal number, which always parses.
    //
    const number = std.fmt.parseFloat(f64, text[number_start..index]) catch unreachable;
    return .{
        .float = number,
    };
}

//
// Returns the index just past the whitespace at the start of `text`, as `parseInt` and
// `parseFloat` skip it: every character JavaScript's `\s` matches.
//
pub fn js_whitespace_end(text: []const u8) usize {
    var index: usize = 0;
    while (index < text.len) {
        const length = terminal_text_module.whitespace_length(text[index..]);
        if (length == 0) {
            break;
        }
        index += length;
    }
    assert(index <= text.len);
    return index;
}

//
// Returns the index just past the run of ASCII digits starting at `start` in `text`.
//
pub fn digits_end(text: []const u8, start: usize) usize {
    assert(start <= text.len);
    var index = start;
    while (index < text.len) {
        if (!std.ascii.isDigit(text[index])) {
            break;
        }
        index += 1;
    }
    return index;
}

//
// Returns the index just past an exponent such as `e5`, `E-3` or `e+10` starting at `start` in
// `text`, or `start` when there is no exponent with at least one digit there, as `parseFloat`
// leaves `1e` and `1e+` without their exponent.
//
pub fn exponent_end(text: []const u8, start: usize) usize {
    assert(start <= text.len);
    if (start == text.len) {
        return start;
    }
    if (text[start] != 'e') {
        if (text[start] != 'E') {
            return start;
        }
    }
    var index = start + 1;
    if (index < text.len) {
        if (text[index] == '+' or text[index] == '-') {
            index += 1;
        }
    }
    const exponent_digits_end = digits_end(text, index);
    if (exponent_digits_end == index) {
        return start;
    }
    return exponent_digits_end;
}

test {
    _ = @import("arg_parser.test.zig");
}
