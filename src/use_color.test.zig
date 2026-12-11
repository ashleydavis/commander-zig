//
// Tests for use_color.zig. Each test builds its own environment map, so the tests never read or
// change the process environment and can run in parallel.
//

const std = @import("std");
const use_color_module = @import("use_color.zig");

//
// One environment variable to set before calling `use_color`.
//
const Variable = struct {
    //
    // The variable's name, such as `NO_COLOR`.
    //
    name: []const u8,

    //
    // The variable's value, which may be empty.
    //
    value: []const u8,
};

//
// Calls `use_color` with an environment holding only `variables`.
//
fn use_color_with(variables: []const Variable) !?bool {
    var environ_map: std.process.Environ.Map = .init(std.testing.allocator);
    defer environ_map.deinit();

    for (variables) |variable| {
        try environ_map.put(variable.name, variable.value);
    }
    return use_color_module.use_color(&environ_map);
}

//
// Goal: with none of the colour variables set, the program decides for itself.
// Method: call with an empty environment and with an unrelated variable, as in the commander.js
// test useColor.test.js.
//
test "use_color returns null when no colour variable is set" {
    try std.testing.expectEqual(@as(?bool, null), try use_color_with(&.{}));
    try std.testing.expectEqual(@as(?bool, null), try use_color_with(&.{
        .{
            .name = "TERM",
            .value = "xterm",
        },
    }));
}

//
// Goal: a non-empty `NO_COLOR` turns colour off and an empty one is ignored, as no-color.org
// says.
// Method: call with `NO_COLOR` set to a word and to the empty string.
//
test "use_color honours a non-empty NO_COLOR" {
    try std.testing.expectEqual(@as(?bool, false), try use_color_with(&.{
        .{
            .name = "NO_COLOR",
            .value = "non-empty",
        },
    }));
    try std.testing.expectEqual(@as(?bool, null), try use_color_with(&.{
        .{
            .name = "NO_COLOR",
            .value = "",
        },
    }));
}

//
// Goal: `CLICOLOR_FORCE` turns colour on whenever it exists, even when empty, and `NO_COLOR` wins
// over it.
// Method: call with `CLICOLOR_FORCE` set to `1`, to the empty string and alongside `NO_COLOR`.
//
test "use_color honours CLICOLOR_FORCE unless NO_COLOR is set" {
    try std.testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
    try std.testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "CLICOLOR_FORCE",
            .value = "",
        },
    }));
    try std.testing.expectEqual(@as(?bool, false), try use_color_with(&.{
        .{
            .name = "NO_COLOR",
            .value = "1",
        },
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
}

//
// Goal: `FORCE_COLOR` turns colour off for `0` and `false` and on for the other values chalk
// accepts, as in useColor.test.js.
// Method: call with each value from that test's table.
//
test "use_color reads FORCE_COLOR" {
    const cases = [_]struct {
        //
        // The value `FORCE_COLOR` is set to.
        //
        value: []const u8,

        //
        // What `use_color` returns for it.
        //
        expected: bool,
    }{
        .{
            .value = "true",
            .expected = true,
        },
        .{
            .value = "false",
            .expected = false,
        },
        .{
            .value = "0",
            .expected = false,
        },
        .{
            .value = "1",
            .expected = true,
        },
        .{
            .value = "2",
            .expected = true,
        },
        .{
            .value = "3",
            .expected = true,
        },
    };
    for (cases) |case| {
        const result = try use_color_with(&.{
            .{
                .name = "FORCE_COLOR",
                .value = case.value,
            },
        });
        try std.testing.expectEqual(@as(?bool, case.expected), result);
    }
}

//
// Goal: an empty `FORCE_COLOR` says nothing, so `CLICOLOR_FORCE` or the program decides, and a
// `FORCE_COLOR` that turns colour off wins over `CLICOLOR_FORCE`.
// Method: call with an empty `FORCE_COLOR` alone and with `CLICOLOR_FORCE`, and with
// `FORCE_COLOR=0` alongside `CLICOLOR_FORCE`.
//
test "use_color passes over an empty FORCE_COLOR" {
    try std.testing.expectEqual(@as(?bool, null), try use_color_with(&.{
        .{
            .name = "FORCE_COLOR",
            .value = "",
        },
    }));
    try std.testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "FORCE_COLOR",
            .value = "",
        },
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
    try std.testing.expectEqual(@as(?bool, false), try use_color_with(&.{
        .{
            .name = "FORCE_COLOR",
            .value = "0",
        },
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
}
