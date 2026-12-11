//
// Tests for terminal.zig. The colour answers are the ones Node 22 gives for the same environment,
// from `tty.WriteStream.prototype.hasColors.call(null, 16, env)`. The terminal tests open a
// pseudo-terminal of their own, so they never depend on where the test run writes.
//

const std = @import("std");
const builtin = @import("builtin");
const terminal_module = @import("terminal.zig");

const testing = std.testing;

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
    return terminal_module.has_colors(&environ_map, os_tag);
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
    try testing.expect(terminal_module.has_colors(null, .windows));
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
    try testing.expect(!terminal_module.has_colors(null, .linux));
    try testing.expectEqual(@as(?[]const u8, null), terminal_module.environment_value(null, "X"));
    try testing.expect(!terminal_module.is_environment_set(null, "X"));
}

//
// Goal: the helpers that stand for Node's regular expressions match what those expressions match.
// Method: check each helper with matching and non-matching text.
//
test "terminal name and version helpers" {
    try testing.expectEqual(@as(usize, 0), terminal_module.leading_digit_count(""));
    try testing.expectEqual(@as(usize, 2), terminal_module.leading_digit_count("12a"));
    try testing.expectEqual(@as(usize, 3), terminal_module.leading_digit_count("123"));

    try testing.expect(terminal_module.is_teamcity_with_colors("2024.1"));
    try testing.expect(!terminal_module.is_teamcity_with_colors("9.a."));
    try testing.expect(!terminal_module.is_teamcity_with_colors("9.1a"));
    try testing.expect(!terminal_module.is_teamcity_with_colors("x"));

    try testing.expect(terminal_module.is_color_term("xterm-256color"));
    try testing.expect(!terminal_module.is_color_term("Xterm-256"[0..4]));
    try testing.expect(terminal_module.is_color_term_pattern("SCREEN"));
    try testing.expect(terminal_module.is_color_term_pattern("CON1X2"));
    try testing.expect(!terminal_module.is_color_term_pattern("con"));
    try testing.expect(!terminal_module.is_color_term_pattern("contour"));
}

//
// Opens a pseudo-terminal pair: the controlling side, where the window size is set, and the
// terminal side a program writes to.
//
const PseudoTerminal = struct {
    controller: std.Io.File,
    terminal: std.Io.File,

    fn open(io: std.Io, columns: u16) !PseudoTerminal {
        const linux = std.os.linux;
        const controller = try std.Io.Dir.openFileAbsolute(io, "/dev/ptmx", .{
            .mode = .read_write,
        });
        errdefer controller.close(io);

        var unlock: c_int = 0;
        try expect_ioctl_success(linux.ioctl(
            controller.handle,
            linux.T.IOCSPTLCK,
            @intFromPtr(&unlock),
        ));
        var number: c_uint = 0;
        try expect_ioctl_success(linux.ioctl(
            controller.handle,
            linux.T.IOCGPTN,
            @intFromPtr(&number),
        ));
        const size: std.posix.winsize = .{
            .row = 24,
            .col = columns,
            .xpixel = 0,
            .ypixel = 0,
        };
        try expect_ioctl_success(linux.ioctl(
            controller.handle,
            linux.T.IOCSWINSZ,
            @intFromPtr(&size),
        ));

        var path_buffer: [64]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buffer, "/dev/pts/{d}", .{number});
        const terminal = try std.Io.Dir.openFileAbsolute(io, path, .{
            .mode = .read_write,
        });
        return .{
            .controller = controller,
            .terminal = terminal,
        };
    }

    fn close(pseudo_terminal: PseudoTerminal, io: std.Io) void {
        pseudo_terminal.terminal.close(io);
        pseudo_terminal.controller.close(io);
    }
};

fn expect_ioctl_success(result: usize) !void {
    try testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(result));
}

//
// Goal: a terminal's column count is read, and a file that is not a terminal has none, as Node
// sets `columns` only on a terminal.
// Method: read the width of a pseudo-terminal set to 123 columns, and of `/dev/null`.
//
test "terminal_columns reads a terminal's width" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const io = testing.io;
    const pseudo_terminal = try PseudoTerminal.open(io, 123);
    defer pseudo_terminal.close(io);

    try testing.expectEqual(@as(?usize, 123), try terminal_module.terminal_columns(
        io,
        pseudo_terminal.terminal,
    ));

    const null_file = try std.Io.Dir.openFileAbsolute(io, "/dev/null", .{
        .mode = .write_only,
    });
    defer null_file.close(io);

    try testing.expectEqual(@as(?usize, null), try terminal_module.terminal_columns(
        io,
        null_file,
    ));
}

//
// Goal: a file shows colour only when it is a terminal and the environment gives colour, as
// commander.js checks `isTTY && hasColors()`.
// Method: check a pseudo-terminal with `TERM=xterm` and with no environment, and `/dev/null`.
//
test "file_has_colors needs a terminal with colour" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const io = testing.io;
    const pseudo_terminal = try PseudoTerminal.open(io, 80);
    defer pseudo_terminal.close(io);

    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    try environ_map.put("TERM", "xterm");
    try testing.expect(try terminal_module.file_has_colors(
        io,
        pseudo_terminal.terminal,
        &environ_map,
    ));
    try testing.expect(!try terminal_module.file_has_colors(io, pseudo_terminal.terminal, null));

    const null_file = try std.Io.Dir.openFileAbsolute(io, "/dev/null", .{
        .mode = .write_only,
    });
    defer null_file.close(io);

    try testing.expect(!try terminal_module.file_has_colors(io, null_file, &environ_map));
}

//
// Goal: `has_ci_colors` is true for the CI services Node lists and for Codeship, else false.
// Method: check a listed service, Codeship, another `CI_NAME` and no environment.
//
test "has_ci_colors" {
    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    try testing.expect(!terminal_module.has_ci_colors(null));
    try testing.expect(!terminal_module.has_ci_colors(&environ_map));
    try environ_map.put("CI_NAME", "other");
    try testing.expect(!terminal_module.has_ci_colors(&environ_map));
    try environ_map.put("CI_NAME", "codeship");
    try testing.expect(terminal_module.has_ci_colors(&environ_map));
    _ = environ_map.swapRemove("CI_NAME");
    try environ_map.put("GITLAB_CI", "");
    try testing.expect(terminal_module.has_ci_colors(&environ_map));
}
