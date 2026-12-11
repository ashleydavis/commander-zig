//
// Tests for value.zig.
//

const std = @import("std");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const Value = value_module.Value;

//
// A list holding a string, a number and a nested list, so copies and frees reach every level.
//
const nested_items = [_]Value{
    .{
        .string = "inner",
    },
    .{
        .integer = 7,
    },
};
const sample_items = [_]Value{
    .{
        .string = "first",
    },
    .{
        .integer = 42,
    },
    .{
        .list = &nested_items,
    },
};
const sample_list: Value = .{
    .list = &sample_items,
};

//
// Writes `value` as JSON into `buffer` and returns the text written.
//
fn write_json_into(buffer: []u8, value: Value) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    try value_module.write_value_json(&writer, value);
    return writer.buffered();
}

//
// Goal: a value that holds no list is returned as it is, with no allocation.
// Method: clone a boolean, a string, an integer and a float with the testing allocator, which
// fails the test on any allocation that is not freed, and compare each copy with its source.
//
test "clone_value returns values without lists unchanged" {
    const gpa = std.testing.allocator;
    const values = [_]Value{
        .{
            .boolean = true,
        },
        .{
            .string = "text",
        },
        .{
            .integer = -3,
        },
        .{
            .float = 2.5,
        },
    };
    for (values) |value| {
        const copy = try value_module.clone_value(gpa, value);
        try std.testing.expect(value_module.are_values_equal(value, copy));
        try std.testing.expectEqual(std.meta.activeTag(value), std.meta.activeTag(copy));
    }
    const copied_string = try value_module.clone_value(gpa, values[1]);
    try std.testing.expectEqual(values[1].string.ptr, copied_string.string.ptr);
}

//
// Goal: a list is copied at every level, so the copy can be freed without touching the source.
// Method: clone a list that holds a nested list, check the copy has its own memory at both levels
// and the same content, then free it.
//
test "clone_value copies nested lists" {
    const gpa = std.testing.allocator;

    const copy = try value_module.clone_value(gpa, sample_list);
    defer value_module.free_value(gpa, copy);

    try std.testing.expect(value_module.are_values_equal(sample_list, copy));
    try std.testing.expect(copy.list.ptr != sample_list.list.ptr);
    try std.testing.expect(copy.list[2].list.ptr != nested_items[0..].ptr);
    try std.testing.expectEqualStrings("inner", copy.list[2].list[0].string);
}

//
// Clones the sample list and frees it, for the allocation failure test.
//
fn clone_and_free_sample(gpa: Allocator) !void {
    const copy = try value_module.clone_value(gpa, sample_list);
    defer value_module.free_value(gpa, copy);

    try std.testing.expect(value_module.are_values_equal(sample_list, copy));
}

//
// Goal: a failed allocation part way through a nested copy frees what was copied so far.
// Method: make each allocation of `clone_value` fail in turn; the checker fails on any leak.
//
test "clone_value frees partial copies when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, clone_and_free_sample, .{});
}

//
// Goal: freeing a value that owns no memory is safe.
// Method: free a boolean and a string with the testing allocator, which would report a bad free.
//
test "free_value leaves values without lists alone" {
    const gpa = std.testing.allocator;
    value_module.free_value(gpa, .{
        .boolean = false,
    });
    value_module.free_value(gpa, .{
        .string = "borrowed",
    });
}

//
// Goal: appending to a missing previous value, or to one that is not a list, starts a new list
// holding only the item, as commander.js does for the first value of a variadic option.
// Method: append to null and to a string default and check the result holds one item.
//
test "append_value starts a new list when there is no previous list" {
    const gpa = std.testing.allocator;
    const item: Value = .{
        .string = "a.txt",
    };

    const from_null = try value_module.append_value(gpa, null, item);
    defer value_module.free_value(gpa, from_null);

    try std.testing.expectEqual(@as(usize, 1), from_null.list.len);
    try std.testing.expectEqualStrings("a.txt", from_null.list[0].string);

    const from_default = try value_module.append_value(gpa, .{
        .string = "default",
    }, item);
    defer value_module.free_value(gpa, from_default);

    try std.testing.expectEqual(@as(usize, 1), from_default.list.len);
    try std.testing.expectEqualStrings("a.txt", from_default.list[0].string);
}

//
// Goal: appending to a list returns a new list with the item last and leaves the previous list
// as it was, so the caller can free the previous list.
// Method: append twice, keeping each result, then check the items and that both lists are
// separate allocations.
//
test "append_value adds the item after the previous items" {
    const gpa = std.testing.allocator;

    const first = try value_module.append_value(gpa, null, .{
        .integer = 1,
    });
    defer value_module.free_value(gpa, first);

    const second = try value_module.append_value(gpa, first, .{
        .integer = 2,
    });
    defer value_module.free_value(gpa, second);

    try std.testing.expectEqual(@as(usize, 1), first.list.len);
    try std.testing.expectEqual(@as(usize, 2), second.list.len);
    try std.testing.expectEqual(@as(i64, 1), second.list[0].integer);
    try std.testing.expectEqual(@as(i64, 2), second.list[1].integer);
    try std.testing.expect(first.list.ptr != second.list.ptr);
}

//
// Appends a nested list to the sample list and frees the result, for the allocation failure test.
//
fn append_and_free_sample(gpa: Allocator) !void {
    const result = try value_module.append_value(gpa, sample_list, sample_list);
    defer value_module.free_value(gpa, result);

    try std.testing.expectEqual(@as(usize, sample_items.len + 1), result.list.len);
    try std.testing.expect(value_module.are_values_equal(sample_list, result.list[3]));
}

//
// Goal: an item that is a list is copied into the result, and a failed allocation at any point
// frees everything copied so far.
// Method: append the sample list to itself, then make each allocation fail in turn.
//
test "append_value copies list items and frees partial results on failure" {
    try append_and_free_sample(std.testing.allocator);
    try std.testing.checkAllAllocationFailures(std.testing.allocator, append_and_free_sample, .{});
}

//
// Goal: values of different kinds are never equal, even when they print alike.
// Method: compare a string with an integer and a boolean with an integer.
//
test "are_values_equal is false for different kinds" {
    try std.testing.expect(!value_module.are_values_equal(.{
        .string = "1",
    }, .{
        .integer = 1,
    }));
    try std.testing.expect(!value_module.are_values_equal(.{
        .boolean = false,
    }, .{
        .integer = 0,
    }));
}

//
// Goal: each kind of value is compared by content.
// Method: compare equal and unequal pairs of every scalar kind.
//
test "are_values_equal compares scalars by content" {
    const equal_pairs = [_][2]Value{
        .{
            .{
                .boolean = true,
            },
            .{
                .boolean = true,
            },
        },
        .{
            .{
                .string = "abc",
            },
            .{
                .string = "abc",
            },
        },
        .{
            .{
                .integer = 9,
            },
            .{
                .integer = 9,
            },
        },
        .{
            .{
                .float = 0.5,
            },
            .{
                .float = 0.5,
            },
        },
    };
    for (equal_pairs) |pair| {
        try std.testing.expect(value_module.are_values_equal(pair[0], pair[1]));
    }

    const unequal_pairs = [_][2]Value{
        .{
            .{
                .boolean = true,
            },
            .{
                .boolean = false,
            },
        },
        .{
            .{
                .string = "abc",
            },
            .{
                .string = "abd",
            },
        },
        .{
            .{
                .integer = 9,
            },
            .{
                .integer = 10,
            },
        },
        .{
            .{
                .float = 0.5,
            },
            .{
                .float = 0.25,
            },
        },
    };
    for (unequal_pairs) |pair| {
        try std.testing.expect(!value_module.are_values_equal(pair[0], pair[1]));
    }
}

//
// Goal: lists are equal only when they have the same length and equal items in order.
// Method: compare the sample list with an equal copy, a shorter list and a list whose nested
// item differs.
//
test "are_values_equal compares lists item by item" {
    const equal_items = [_]Value{
        .{
            .string = "first",
        },
        .{
            .integer = 42,
        },
        .{
            .list = &nested_items,
        },
    };
    try std.testing.expect(value_module.are_values_equal(sample_list, .{
        .list = &equal_items,
    }));

    try std.testing.expect(!value_module.are_values_equal(sample_list, .{
        .list = equal_items[0..2],
    }));

    const other_nested = [_]Value{
        .{
            .string = "inner",
        },
        .{
            .integer = 8,
        },
    };
    const differing_items = [_]Value{
        .{
            .string = "first",
        },
        .{
            .integer = 42,
        },
        .{
            .list = &other_nested,
        },
    };
    try std.testing.expect(!value_module.are_values_equal(sample_list, .{
        .list = &differing_items,
    }));
}

//
// Goal: values are written the way `JSON.stringify` writes them, which help shows for defaults.
// Method: write each kind of value into a fixed buffer and compare the text.
//
test "write_value_json writes each kind as JSON" {
    var buffer: [128]u8 = undefined;
    try std.testing.expectEqualStrings("true", try write_json_into(&buffer, .{
        .boolean = true,
    }));
    try std.testing.expectEqualStrings("false", try write_json_into(&buffer, .{
        .boolean = false,
    }));
    try std.testing.expectEqualStrings("\"text\"", try write_json_into(&buffer, .{
        .string = "text",
    }));
    try std.testing.expectEqualStrings("-8080", try write_json_into(&buffer, .{
        .integer = -8080,
    }));
    try std.testing.expectEqualStrings("1.5", try write_json_into(&buffer, .{
        .float = 1.5,
    }));
    try std.testing.expectEqualStrings("[]", try write_json_into(&buffer, .{
        .list = &.{},
    }));
    try std.testing.expectEqualStrings(
        "[\"first\",42,[\"inner\",7]]",
        try write_json_into(&buffer, sample_list),
    );
}

//
// Goal: a write that does not fit reports the writer's error instead of writing part silently.
// Method: write a string into a buffer too small for it.
//
test "write_value_json returns the writer error when the output does not fit" {
    var buffer: [3]u8 = undefined;
    try std.testing.expectError(error.WriteFailed, write_json_into(&buffer, .{
        .string = "too long",
    }));
}

//
// Goal: strings are escaped as `JSON.stringify` escapes them: quotes, backslashes and control
// characters, with the short escapes where JSON has them and `\u00XX` for the rest.
// Method: write a string holding each kind of character and compare with the text
// `JSON.stringify` returns for it.
//
test "write_string_json escapes quotes, backslashes and control characters" {
    var buffer: [128]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try value_module.write_string_json(&writer, "a\"b\\c\nd\re\tf\x08g\x0ch\x01i\x1fj");
    try std.testing.expectEqualStrings(
        "\"a\\\"b\\\\c\\nd\\re\\tf\\bg\\fh\\u0001i\\u001fj\"",
        writer.buffered(),
    );
}

//
// Goal: the source of a value has the names commander.js uses for `getOptionValueSource()`.
// Method: compare each tag name with the commander.js string.
//
test "ValueSource names match commander.js" {
    try std.testing.expectEqualStrings("default", @tagName(value_module.ValueSource.default));
    try std.testing.expectEqualStrings("config", @tagName(value_module.ValueSource.config));
    try std.testing.expectEqualStrings("env", @tagName(value_module.ValueSource.env));
    try std.testing.expectEqualStrings("cli", @tagName(value_module.ValueSource.cli));
    try std.testing.expectEqualStrings("implied", @tagName(value_module.ValueSource.implied));
}

//
// Goal: a float that is not finite is written as `null`, as JSON.stringify writes it.
// Method: write NaN and both infinities.
//
test "write_value_json writes floats that are not finite as null" {
    const floats = [_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64) };
    for (floats) |float| {
        var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer output.deinit();

        try value_module.write_value_json(&output.writer, .{ .float = float });
        try std.testing.expectEqualStrings("null", output.written());
    }
}

//
// Goal: numbers are written as JavaScript's `String()` writes them.
// Method: write each number and compare with what node prints for `String(n)`.
//
test "write_number_text writes numbers as JavaScript does" {
    const cases = [_]struct { f64, []const u8 }{
        .{ std.math.nan(f64), "NaN" },
        .{ std.math.inf(f64), "Infinity" },
        .{ -std.math.inf(f64), "-Infinity" },
        .{ -0.0, "0" },
        .{ 0.5, "0.5" },
        .{ 123.25, "123.25" },
        .{ 1e21, "1e+21" },
        .{ 1.5e-7, "1.5e-7" },
        .{ -1e-7, "-1e-7" },
        .{ 2.5e30, "2.5e+30" },
        .{ 1e-6, "0.000001" },
        .{ 999999999999999900000.0, "999999999999999900000" },
    };
    for (cases) |case| {
        var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer output.deinit();

        try value_module.write_number_text(&output.writer, case[0]);
        try std.testing.expectEqualStrings(case[1], output.written());
    }
}

//
// Goal: values are written as JavaScript's `String()` writes them.
// Method: write a list holding each kind of value and compare with node's
// `String([true, "a", 3, [1, 2]])`, then write false and a float.
//
test "write_value_text writes values as JavaScript does" {
    const inner = [_]Value{
        .{
            .integer = 1,
        },
        .{
            .integer = 2,
        },
    };
    const items = [_]Value{
        .{
            .boolean = true,
        },
        .{
            .string = "a",
        },
        .{
            .integer = 3,
        },
        .{
            .list = &inner,
        },
    };
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();

    try value_module.write_value_text(&output.writer, .{ .list = &items });
    try value_module.write_value_text(&output.writer, .{ .boolean = false });
    try value_module.write_value_text(&output.writer, .{ .float = 0.5 });
    try std.testing.expectEqualStrings("true,a,3,1,2false0.5", output.written());
}

//
// Goal: two values are the same list only when both are lists over the same memory, as `===`
// compares two JavaScript arrays.
// Method: compare a list with itself, with an equal copy, with a shorter slice of it, with a
// value that is not a list, and with null.
//
test "is_same_list compares list memory" {
    const items = [_]Value{
        .{
            .integer = 1,
        },
        .{
            .integer = 2,
        },
    };
    var copy = items;
    const list: Value = .{
        .list = &items,
    };
    try std.testing.expect(value_module.is_same_list(list, list));
    try std.testing.expect(!value_module.is_same_list(list, .{ .list = &copy }));
    try std.testing.expect(!value_module.is_same_list(list, .{ .list = items[0..1] }));
    try std.testing.expect(!value_module.is_same_list(list, .{ .integer = 1 }));
    try std.testing.expect(!value_module.is_same_list(.{ .integer = 1 }, list));
    try std.testing.expect(!value_module.is_same_list(null, list));
    try std.testing.expect(!value_module.is_same_list(list, null));
}
