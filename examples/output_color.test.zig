//
// Tests for output_color.zig. The `has_colors` answers are the ones Node 22 gives for the same
// environment, from `tty.WriteStream.prototype.hasColors.call(null, 16, env)`. Each test builds
// its own environment map, so the tests never read or change the process environment.
//

const std = @import("std");
const commander = @import("commander");
const output_color_module = @import("output_color.zig");

const testing = std.testing;

//
// Goal: `output_color` gives always or never when the colour variables say so, colour only on a
// terminal when Node gives the terminal colour, and never otherwise.
// Method: call with `FORCE_COLOR=1`, `NO_COLOR=1`, `TERM=xterm` and an empty environment.
//
test "output_color decides from the environment" {
    const Case = struct {
        variables: []const Variable,
        expected: commander.Color,
    };
    const cases = [_]Case{
        .{
            .variables = &.{.{ .name = "FORCE_COLOR", .value = "1" }},
            .expected = .always,
        },
        .{
            .variables = &.{.{ .name = "NO_COLOR", .value = "1" }},
            .expected = .never,
        },
        .{
            .variables = &.{.{ .name = "TERM", .value = "xterm" }},
            .expected = .when_terminal,
        },
        .{
            .variables = &.{},
            .expected = .never,
        },
    };
    for (cases) |case| {
        var environ_map: std.process.Environ.Map = .init(testing.allocator);
        defer environ_map.deinit();

        for (case.variables) |each_variable| {
            try environ_map.put(each_variable.name, each_variable.value);
        }
        try testing.expectEqual(case.expected, output_color_module.output_color(&environ_map));
    }
}

//
// One environment variable to set.
//
const Variable = struct {
    //
    // The variable's name, such as `TERM`.
    //
    name: []const u8,

    //
    // The variable's value, which may be empty.
    //
    value: []const u8,
};

//
// One environment and the answer Node's `hasColors()` gives for it on Linux.
//
const ColorCase = struct {
    //
    // The variables of the environment.
    //
    variables: []const Variable,

    //
    // What `hasColors()` returns.
    //
    has_colors: bool,
};

//
// Returns a case with one variable, to keep the table below short. The arguments are comptime so
// the variable list is a constant rather than a value on this function's stack.
//
fn one(comptime name: []const u8, comptime value: []const u8, comptime has_colors: bool) ColorCase {
    return .{
        .variables = &.{
            .{
                .name = name,
                .value = value,
            },
        },
        .has_colors = has_colors,
    };
}

//
// Returns one variable, to keep the table below short.
//
fn variable(name: []const u8, value: []const u8) Variable {
    return .{
        .name = name,
        .value = value,
    };
}

//
// Returns a case with two variables, with comptime arguments for the reason `one` gives.
//
fn two(comptime first: Variable, comptime second: Variable, comptime has_colors: bool) ColorCase {
    return .{
        .variables = &.{ first, second },
        .has_colors = has_colors,
    };
}

//
// Calls `has_colors` with an environment holding only `variables`, on `os_tag`.
//
fn has_colors_with(variables: []const Variable, os_tag: std.Target.Os.Tag) !bool {
    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    for (variables) |each_variable| {
        try environ_map.put(each_variable.name, each_variable.value);
    }
    return output_color_module.has_colors(&environ_map, os_tag);
}

//
// Goal: every branch of Node's `getColorDepth` gives the same colour answer here.
// Method: check each environment in a table built from Node's own answers, on Linux.
//
test "has_colors matches Node for each environment" {
    const cases = [_]ColorCase{
        .{
            .variables = &.{},
            .has_colors = false,
        },
        one("FORCE_COLOR", "", true),
        one("FORCE_COLOR", "1", true),
        one("FORCE_COLOR", "true", true),
        one("FORCE_COLOR", "2", true),
        one("FORCE_COLOR", "3", true),
        one("FORCE_COLOR", "0", false),
        one("FORCE_COLOR", "yes", false),
        two(variable("NODE_DISABLE_COLORS", ""), variable("TERM", "xterm"), false),
        two(variable("NO_COLOR", ""), variable("TERM", "xterm"), false),
        one("TERM", "dumb", false),
        one("TMUX", "1", true),
        one("TMUX", "", false),
        two(variable("TF_BUILD", ""), variable("AGENT_NAME", ""), true),
        one("TF_BUILD", "1", false),
        one("CI", "", false),
        two(variable("CI", "1"), variable("GITHUB_ACTIONS", ""), true),
        two(variable("CI", "1"), variable("TRAVIS", "1"), true),
        two(variable("CI", "1"), variable("CI_NAME", "codeship"), true),
        two(variable("CI", "1"), variable("CI_NAME", "other"), false),
        two(variable("CI", "1"), variable("TERM", "xterm"), false),
        one("TEAMCITY_VERSION", "9.1.0", true),
        one("TEAMCITY_VERSION", "9.0.1", false),
        one("TEAMCITY_VERSION", "10.0", true),
        one("TEAMCITY_VERSION", "8.5", false),
        one("TEAMCITY_VERSION", "9.00.1", false),
        one("TEAMCITY_VERSION", "9.01.", true),
        one("TEAMCITY_VERSION", "9.", false),
        one("TEAMCITY_VERSION", "9.1", false),
        one("TEAMCITY_VERSION", "10", false),
        one("TEAMCITY_VERSION", "", false),
        one("TERM_PROGRAM", "iTerm.app", true),
        one("TERM_PROGRAM", "HyperTerm", true),
        one("TERM_PROGRAM", "MacTerm", true),
        one("TERM_PROGRAM", "Apple_Terminal", true),
        one("TERM_PROGRAM", "vscode", false),
        one("COLORTERM", "truecolor", true),
        one("COLORTERM", "24bit", true),
        one("COLORTERM", "yes", true),
        one("COLORTERM", "", false),
        one("TERM", "my-truecolor", true),
        one("TERM", "xterm-256color", true),
        one("TERM", "XTERM-KITTY", true),
        one("TERM", "st", true),
        one("TERM", "mosh", true),
        one("TERM", "Linux", true),
        one("TERM", "ansi", true),
        one("TERM", "direct", true),
        one("TERM", "colorful", true),
        one("TERM", "con80x25", true),
        one("TERM", "con80x", false),
        one("TERM", "conx2", true),
        one("TERM", "conX2", true),
        one("TERM", "cona2", false),
        one("TERM", "rxvt", true),
        one("TERM", "screen-256", true),
        one("TERM", "vt100", true),
        one("TERM", "vt220", true),
        one("TERM", "vt52", false),
        one("TERM", "unknown", false),
        one("TERM", "", false),
    };
    for (cases) |case| {
        const result = try has_colors_with(case.variables, .linux);
        if (result != case.has_colors) {
            std.debug.print("\nenvironment: {any}\n", .{case.variables});
        }
        try testing.expectEqual(case.has_colors, result);
    }
}

//
// Goal: on Windows a terminal shows colour unless the environment turns it off, as Node's
// `getColorDepth` gives 16 colours or more on every Windows version.
// Method: check an empty environment, `NO_COLOR` and `TERM=dumb` with the Windows system tag.
//
test "has_colors on Windows" {
    try testing.expect(try has_colors_with(&.{}, .windows));
    try testing.expect(output_color_module.has_colors(null, .windows));
    try testing.expect(!try has_colors_with(&.{
        .{
            .name = "NO_COLOR",
            .value = "1",
        },
    }, .windows));
    try testing.expect(!try has_colors_with(&.{
        .{
            .name = "TERM",
            .value = "dumb",
        },
    }, .windows));
}

//
// Goal: with no environment at all, a terminal elsewhere than Windows shows no colour, as Node's
// `getColorDepth({})` gives two colours.
// Method: call with a null environment.
//
test "has_colors with no environment" {
    try testing.expect(!output_color_module.has_colors(null, .linux));
    try testing.expectEqual(@as(?[]const u8, null), output_color_module.environment_value(null, "X"));
    try testing.expect(!output_color_module.is_environment_set(null, "X"));
}

//
// Goal: the helpers that stand for Node's regular expressions match what those expressions match.
// Method: check each helper with matching and non-matching text.
//
test "terminal name and version helpers" {
    try testing.expectEqual(@as(usize, 0), output_color_module.leading_digit_count(""));
    try testing.expectEqual(@as(usize, 2), output_color_module.leading_digit_count("12a"));
    try testing.expectEqual(@as(usize, 3), output_color_module.leading_digit_count("123"));

    try testing.expect(output_color_module.is_teamcity_with_colors("2024.1"));
    try testing.expect(!output_color_module.is_teamcity_with_colors("9.a."));
    try testing.expect(!output_color_module.is_teamcity_with_colors("9.1a"));
    try testing.expect(!output_color_module.is_teamcity_with_colors("x"));

    try testing.expect(output_color_module.is_color_term("xterm-256color"));
    try testing.expect(!output_color_module.is_color_term("Xterm-256"[0..4]));
    try testing.expect(output_color_module.is_color_term_pattern("SCREEN"));
    try testing.expect(output_color_module.is_color_term_pattern("CON1X2"));
    try testing.expect(!output_color_module.is_color_term_pattern("con"));
    try testing.expect(!output_color_module.is_color_term_pattern("contour"));
}

//
// Goal: `has_ci_colors` is true for the CI services Node lists and for Codeship, else false.
// Method: check a listed service, Codeship, another `CI_NAME` and no environment.
//
test "has_ci_colors" {
    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    try testing.expect(!output_color_module.has_ci_colors(null));
    try testing.expect(!output_color_module.has_ci_colors(&environ_map));
    try environ_map.put("CI_NAME", "other");
    try testing.expect(!output_color_module.has_ci_colors(&environ_map));
    try environ_map.put("CI_NAME", "codeship");
    try testing.expect(output_color_module.has_ci_colors(&environ_map));
    _ = environ_map.swapRemove("CI_NAME");
    try environ_map.put("GITLAB_CI", "");
    try testing.expect(output_color_module.has_ci_colors(&environ_map));
}

//
// Calls `use_color` with an environment holding only `variables`.
//
fn use_color_with(variables: []const Variable) !?bool {
    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    for (variables) |each_variable| {
        try environ_map.put(each_variable.name, each_variable.value);
    }
    return output_color_module.use_color(&environ_map);
}

//
// Goal: with none of the colour variables set, the program decides for itself.
// Method: call with an empty environment and with an unrelated variable, as in the commander.js
// test useColor.test.js.
//
test "use_color returns null when no colour variable is set" {
    try testing.expectEqual(@as(?bool, null), try use_color_with(&.{}));
    try testing.expectEqual(@as(?bool, null), try use_color_with(&.{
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
    try testing.expectEqual(@as(?bool, false), try use_color_with(&.{
        .{
            .name = "NO_COLOR",
            .value = "non-empty",
        },
    }));
    try testing.expectEqual(@as(?bool, null), try use_color_with(&.{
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
    try testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
    try testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "CLICOLOR_FORCE",
            .value = "",
        },
    }));
    try testing.expectEqual(@as(?bool, false), try use_color_with(&.{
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
        try testing.expectEqual(@as(?bool, case.expected), result);
    }
}

//
// Goal: an empty `FORCE_COLOR` says nothing, so `CLICOLOR_FORCE` or the program decides, and a
// `FORCE_COLOR` that turns colour off wins over `CLICOLOR_FORCE`.
// Method: call with an empty `FORCE_COLOR` alone and with `CLICOLOR_FORCE`, and with
// `FORCE_COLOR=0` alongside `CLICOLOR_FORCE`.
//
test "use_color passes over an empty FORCE_COLOR" {
    try testing.expectEqual(@as(?bool, null), try use_color_with(&.{
        .{
            .name = "FORCE_COLOR",
            .value = "",
        },
    }));
    try testing.expectEqual(@as(?bool, true), try use_color_with(&.{
        .{
            .name = "FORCE_COLOR",
            .value = "",
        },
        .{
            .name = "CLICOLOR_FORCE",
            .value = "1",
        },
    }));
    try testing.expectEqual(@as(?bool, false), try use_color_with(&.{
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
