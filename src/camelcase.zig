//
// Converts a dashed option name such as `dry-run` into the camel-case key `dryRun` that the
// parsed option value is stored under, the same conversion commander.js makes.
//

const std = @import("std");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

//
// Joins the dash-separated words of `name`, upper-casing the first letter of every word after
// the first. Commands store option values under this key, and `implies` and `conflicts` refer to
// options by it. Returns a string owned by the caller.
//
pub fn camelcase(gpa: Allocator, name: []const u8) Allocator.Error![]u8 {
    const result = try gpa.alloc(u8, name.len);
    errdefer gpa.free(result);

    var result_length: usize = 0;
    var is_word_start = false;
    for (name) |character| {
        if (character == '-') {
            is_word_start = true;
            continue;
        }
        if (is_word_start) {
            result[result_length] = std.ascii.toUpper(character);
        } else {
            result[result_length] = character;
        }
        is_word_start = false;
        result_length += 1;
    }
    assert(result_length <= name.len);

    if (result_length < name.len) {
        return gpa.realloc(result, result_length);
    }
    return result;
}

test {
    _ = @import("camelcase.test.zig");
}
