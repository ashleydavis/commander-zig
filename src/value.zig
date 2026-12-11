//
// Holds the value of an option or a command-argument after parsing, and the functions that copy,
// free, compare and print such a value. commander.js stores any JavaScript value; this union
// covers the kinds a command line produces and the kinds a custom parser returns.
//

const std = @import("std");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

//
// The value of an option or a command-argument. Strings are borrowed: they point into the
// argument list, the environment map or a literal in the program, which all outlive the parse.
// A list is owned by whoever stores the value, which is how a variadic option collects its values
// without the caller managing memory.
//
pub const Value = union(enum) {
    //
    // A flag that is present or absent, such as `--debug` or `--no-colour`.
    //
    boolean: bool,

    //
    // Text from the command line, the environment or a default.
    //
    string: []const u8,

    //
    // A whole number, produced by a parser such as the integer parser.
    //
    integer: i64,

    //
    // A number with a fraction, produced by a parser such as the float parser.
    //
    float: f64,

    //
    // The values a variadic option or command-argument collected, in the order they were given.
    //
    list: []const Value,
};

//
// Where an option value came from, so a program can tell a default from a value the user typed.
// The names match the strings commander.js uses for `getOptionValueSource()`.
//
pub const ValueSource = enum {
    //
    // The default given when the option was declared.
    //
    default,

    //
    // A value the program set from its own configuration, through `set_option_value_with_source`.
    //
    config,

    //
    // An environment variable named by the option.
    //
    env,

    //
    // The command line.
    //
    cli,

    //
    // Another option that implies this one.
    //
    implied,
};

//
// Copies a value so the copy can be stored by its new owner. Strings are borrowed in both, so
// only lists are allocated. Returns the copy, owned by the caller, who frees it with `free_value`.
//
pub fn clone_value(gpa: Allocator, value: Value) Allocator.Error!Value {
    switch (value) {
        .list => |items| {
            const copies = try gpa.alloc(Value, items.len);
            var copied_count: usize = 0;
            errdefer {
                for (copies[0..copied_count]) |copy| {
                    free_value(gpa, copy);
                }
                gpa.free(copies);
            }
            for (items, 0..) |item, index| {
                copies[index] = try clone_value(gpa, item);
                copied_count += 1;
            }
            assert(copied_count == items.len);
            return .{
                .list = copies,
            };
        },
        else => {
            return value;
        },
    }
}

//
// Frees a value made by `clone_value`, `append_value` or a parser. Only lists own memory, so every
// other kind is left alone.
//
pub fn free_value(gpa: Allocator, value: Value) void {
    switch (value) {
        .list => |items| {
            for (items) |item| {
                free_value(gpa, item);
            }
            gpa.free(items);
        },
        else => {},
    }
}

//
// Builds the list that results from adding `item` to `previous`, the way commander.js collects
// the values of a variadic option. When `previous` is missing or is not a list, the result holds
// only `item`. `previous` is borrowed and left untouched; the result is owned by the caller.
// A custom parser for a variadic option calls this to collect the values it parses.
//
pub fn append_value(gpa: Allocator, previous: ?Value, item: Value) Allocator.Error!Value {
    var previous_items: []const Value = &.{};
    if (previous) |previous_value| {
        switch (previous_value) {
            .list => |items| {
                previous_items = items;
            },
            else => {},
        }
    }

    const items = try gpa.alloc(Value, previous_items.len + 1);
    var copied_count: usize = 0;
    errdefer {
        for (items[0..copied_count]) |copy| {
            free_value(gpa, copy);
        }
        gpa.free(items);
    }

    for (previous_items, 0..) |previous_item, index| {
        items[index] = try clone_value(gpa, previous_item);
        copied_count += 1;
    }
    items[previous_items.len] = try clone_value(gpa, item);
    copied_count += 1;
    assert(copied_count == items.len);
    return .{
        .list = items,
    };
}

//
// Returns whether `left` and `right` are both lists holding the same items in the same memory,
// the Zig form of JavaScript's `===` on two arrays. commander.js `_collectValue` uses it to tell
// whether the previous value of a variadic argument is the default itself.
//
pub fn is_same_list(left: ?Value, right: ?Value) bool {
    const left_value = left orelse {
        return false;
    };
    const right_value = right orelse {
        return false;
    };
    if (left_value != .list) {
        return false;
    }
    if (right_value != .list) {
        return false;
    }
    if (left_value.list.len != right_value.list.len) {
        return false;
    }
    return left_value.list.ptr == right_value.list.ptr;
}

//
// Compares two values by content. The parser uses it the way commander.js uses `===` on
// primitives: to tell whether a value came from a negated option by comparing it with that
// option's preset.
//
pub fn are_values_equal(left: Value, right: Value) bool {
    if (std.meta.activeTag(left) != std.meta.activeTag(right)) {
        return false;
    }
    switch (left) {
        .boolean => |left_boolean| {
            return left_boolean == right.boolean;
        },
        .string => |left_string| {
            return std.mem.eql(u8, left_string, right.string);
        },
        .integer => |left_integer| {
            return left_integer == right.integer;
        },
        .float => |left_float| {
            return left_float == right.float;
        },
        .list => |left_items| {
            const right_items = right.list;
            if (left_items.len != right_items.len) {
                return false;
            }
            for (left_items, right_items) |left_item, right_item| {
                if (!are_values_equal(left_item, right_item)) {
                    return false;
                }
            }
            return true;
        },
    }
}

//
// Writes a value as JSON, which is how commander.js shows defaults, presets and choices in help:
// `"text"`, `true`, `8080` or `["a","b"]`.
//
pub fn write_value_json(writer: *std.Io.Writer, value: Value) std.Io.Writer.Error!void {
    switch (value) {
        .boolean => |boolean| {
            if (boolean) {
                try writer.writeAll("true");
            } else {
                try writer.writeAll("false");
            }
        },
        .string => |string| {
            try write_string_json(writer, string);
        },
        .integer => |integer| {
            try writer.print("{d}", .{integer});
        },
        .float => |float| {
            if (!std.math.isFinite(float)) {
                try writer.writeAll("null");
                return;
            }
            try writer.print("{d}", .{float});
        },
        .list => |items| {
            try writer.writeByte('[');
            for (items, 0..) |item, index| {
                if (index > 0) {
                    try writer.writeByte(',');
                }
                try write_value_json(writer, item);
            }
            try writer.writeByte(']');
        },
    }
}

//
// Writes a value as JavaScript's `String()` turns it into text, which is how commander.js puts a
// value into a message such as "option '--port [n]' argument '20' is invalid.": text as it is,
// `true` or `false`, numbers as `write_number_text` writes them, and a list as its items joined
// with commas.
//
pub fn write_value_text(writer: *std.Io.Writer, value: Value) std.Io.Writer.Error!void {
    switch (value) {
        .boolean => |boolean| {
            if (boolean) {
                try writer.writeAll("true");
            } else {
                try writer.writeAll("false");
            }
        },
        .string => |string| {
            try writer.writeAll(string);
        },
        .integer => |integer| {
            try writer.print("{d}", .{integer});
        },
        .float => |float| {
            try write_number_text(writer, float);
        },
        .list => |items| {
            for (items, 0..) |item, index| {
                if (index > 0) {
                    try writer.writeByte(',');
                }
                try write_value_text(writer, item);
            }
        },
    }
}

//
// Writes a number as JavaScript's `String()` does: `NaN`, `Infinity`, `-Infinity`, plain digits
// such as `100` or `0.5` for magnitudes from 1e-6 up to 1e21, and the shortest digits with an
// exponent such as `1e+21` or `1.5e-7` otherwise. Negative zero is written `0`. Programs that
// print parsed numbers, such as the examples, use it to print what commander.js programs print.
//
pub fn write_number_text(writer: *std.Io.Writer, number: f64) std.Io.Writer.Error!void {
    if (std.math.isNan(number)) {
        return writer.writeAll("NaN");
    }
    if (std.math.isInf(number)) {
        if (number < 0) {
            return writer.writeAll("-Infinity");
        }
        return writer.writeAll("Infinity");
    }
    if (number == 0) {
        return writer.writeByte('0');
    }

    //
    // `Number.prototype.toString` writes plain digits from 1e-6 up to, but not including, 1e21.
    //
    const magnitude = @abs(number);
    if (magnitude >= 1e-6) {
        if (magnitude < 1e21) {
            return writer.print("{d}", .{number});
        }
    }

    //
    // Zig writes the shortest digits with an exponent such as `1e21` or `1.5e-7`; JavaScript
    // puts a `+` before a positive exponent.
    //
    var buffer: [64]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{e}", .{number}) catch unreachable;
    assert(text.len < buffer.len);
    const exponent_index = std.mem.indexOfScalar(u8, text, 'e').?;
    try writer.writeAll(text[0 .. exponent_index + 1]);
    if (text[exponent_index + 1] != '-') {
        try writer.writeByte('+');
    }
    try writer.writeAll(text[exponent_index + 1 ..]);
}

//
// Writes text as a JSON string with quotes and escapes, matching `JSON.stringify` for a string.
//
pub fn write_string_json(writer: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try writer.writeByte('"');
    for (text) |character| {
        switch (character) {
            '"' => {
                try writer.writeAll("\\\"");
            },
            '\\' => {
                try writer.writeAll("\\\\");
            },
            '\n' => {
                try writer.writeAll("\\n");
            },
            '\r' => {
                try writer.writeAll("\\r");
            },
            '\t' => {
                try writer.writeAll("\\t");
            },
            0x08 => {
                try writer.writeAll("\\b");
            },
            0x0c => {
                try writer.writeAll("\\f");
            },
            else => {
                if (character < 0x20) {
                    try writer.print("\\u{x:0>4}", .{character});
                } else {
                    try writer.writeByte(character);
                }
            },
        }
    }
    try writer.writeByte('"');
}

test {
    _ = @import("value.test.zig");
}
