//
// Reads what the terminal an output goes to offers: its column count and whether it shows colour.
// Commander's default output settings use it, as commander.js reads `process.stdout.columns` and
// `process.stdout.hasColors()`, which Node works out the same way.
//

const std = @import("std");
const builtin = @import("builtin");

const Environ = std.process.Environ;
const assert = std.debug.assert;

//
// Returns the column count of the terminal `file` writes to, or null when `file` is not a
// terminal. It is Node's `columns` of a `tty.WriteStream`, which Node reads the same way, and
// which commander.js uses as the help width.
//
pub fn terminal_columns(io: std.Io, file: std.Io.File) std.Io.Cancelable!?usize {
    switch (builtin.os.tag) {
        .windows => {
            if (!try file.isTty(io)) {
                return null;
            }
            var get_console_info = std.os.windows.CONSOLE.USER_IO.GET_SCREEN_BUFFER_INFO;
            switch (try get_console_info.operate(io, file)) {
                .SUCCESS => {
                    return @intCast(get_console_info.Data.dwWindowSize.X);
                },
                else => {
                    return null;
                },
            }
        },
        .wasi => {
            return null;
        },
        else => {
            //
            // Reading the window size succeeds only on a terminal, so a failure means `file` is
            // not one.
            //
            var size: std.posix.winsize = .{
                .row = 0,
                .col = 0,
                .xpixel = 0,
                .ypixel = 0,
            };
            const result = (try io.operate(.{
                .device_io_control = .{
                    .file = file,
                    .code = std.posix.T.IOCGWINSZ,
                    .arg = &size,
                },
            })).device_io_control;
            if (result < 0) {
                return null;
            }
            return size.col;
        },
    }
}

//
// Returns whether `file` is a terminal that shows colour: Node's `isTTY && hasColors()` for a
// `tty.WriteStream` of `file`, with the environment in `environ_map` (null for none) and the
// system the program runs on.
//
pub fn file_has_colors(
    io: std.Io,
    file: std.Io.File,
    environ_map: ?*const Environ.Map,
) std.Io.Cancelable!bool {
    if (!try file.isTty(io)) {
        return false;
    }
    return has_colors(environ_map, builtin.os.tag);
}

//
// Returns whether a terminal shows at least 16 colours, as Node's `tty.WriteStream.hasColors()`
// answers from the environment in `environ_map` (null for none) on the system `os_tag`. It is
// Node's `getColorDepth` reduced to that question: every branch of `getColorDepth` that gives 16
// colours or more gives true. On Windows that is every branch past the environment checks, so the
// Windows version number Node reads there is not needed.
//
pub fn has_colors(environ_map: ?*const Environ.Map, os_tag: std.Target.Os.Tag) bool {
    if (environment_value(environ_map, "FORCE_COLOR")) |force_color| {
        const forcing_values = [_][]const u8{ "", "1", "true", "2", "3" };
        for (forcing_values) |forcing_value| {
            if (std.mem.eql(u8, force_color, forcing_value)) {
                return true;
            }
        }
        return false;
    }
    if (environment_value(environ_map, "NODE_DISABLE_COLORS") != null) {
        return false;
    }
    if (environment_value(environ_map, "NO_COLOR") != null) {
        return false;
    }
    if (environment_value(environ_map, "TERM")) |term| {
        if (std.mem.eql(u8, term, "dumb")) {
            return false;
        }
    }
    if (os_tag == .windows) {
        return true;
    }
    if (is_environment_set(environ_map, "TMUX")) {
        return true;
    }
    if (environment_value(environ_map, "TF_BUILD") != null) {
        if (environment_value(environ_map, "AGENT_NAME") != null) {
            return true;
        }
    }
    if (environment_value(environ_map, "CI") != null) {
        return has_ci_colors(environ_map);
    }
    if (environment_value(environ_map, "TEAMCITY_VERSION")) |version| {
        return is_teamcity_with_colors(version);
    }
    if (environment_value(environ_map, "TERM_PROGRAM")) |program| {
        const color_programs = [_][]const u8{
            "iTerm.app",
            "HyperTerm",
            "MacTerm",
            "Apple_Terminal",
        };
        for (color_programs) |color_program| {
            if (std.mem.eql(u8, program, color_program)) {
                return true;
            }
        }
    }
    if (environment_value(environ_map, "COLORTERM")) |color_term| {
        if (std.mem.eql(u8, color_term, "truecolor")) {
            return true;
        }
        if (std.mem.eql(u8, color_term, "24bit")) {
            return true;
        }
    }
    if (environment_value(environ_map, "TERM")) |term| {
        if (is_color_term(term)) {
            return true;
        }
    }
    return is_environment_set(environ_map, "COLORTERM");
}

//
// Returns the value of the environment variable `name`, or null when it is not set or there is
// no environment.
//
pub fn environment_value(environ_map: ?*const Environ.Map, name: []const u8) ?[]const u8 {
    const map = environ_map orelse return null;
    return map.get(name);
}

//
// Returns whether the environment variable `name` is set to a non-empty value, as a JavaScript
// truth test of `env[name]` checks.
//
pub fn is_environment_set(environ_map: ?*const Environ.Map, name: []const u8) bool {
    const value = environment_value(environ_map, name) orelse return false;
    return value.len > 0;
}

//
// Returns whether Node gives a continuous integration service colour: one of the services Node
// lists is named in the environment, or `CI_NAME` is `codeship`. Node checks this when `CI` is
// set; each service it lists gets 256 colours or more.
//
pub fn has_ci_colors(environ_map: ?*const Environ.Map) bool {
    const color_services = [_][]const u8{
        "APPVEYOR",
        "BUILDKITE",
        "CIRCLECI",
        "DRONE",
        "GITEA_ACTIONS",
        "GITHUB_ACTIONS",
        "GITLAB_CI",
        "TRAVIS",
    };
    for (color_services) |service| {
        if (environment_value(environ_map, service) != null) {
            return true;
        }
    }
    const ci_name = environment_value(environ_map, "CI_NAME") orelse return false;
    return std.mem.eql(u8, ci_name, "codeship");
}

//
// Returns whether a TeamCity version shows colour: it matches Node's
// `/^(9\.(0*[1-9]\d*)\.|\d{2,}\.)/`, which is version 9.1 or later.
//
pub fn is_teamcity_with_colors(version: []const u8) bool {
    const major_length = leading_digit_count(version);
    if (major_length >= 2) {
        if (major_length < version.len) {
            if (version[major_length] == '.') {
                return true;
            }
        }
    }
    if (!std.mem.startsWith(u8, version, "9.")) {
        return false;
    }
    const minor = version[2..];
    const minor_length = leading_digit_count(minor);
    if (minor_length == 0) {
        return false;
    }
    if (minor_length == minor.len) {
        return false;
    }
    if (minor[minor_length] != '.') {
        return false;
    }
    for (minor[0..minor_length]) |digit| {
        if (digit != '0') {
            return true;
        }
    }
    return false;
}

//
// Returns how many ASCII digits `text` starts with.
//
pub fn leading_digit_count(text: []const u8) usize {
    var count: usize = 0;
    while (count < text.len) {
        if (!std.ascii.isDigit(text[count])) {
            break;
        }
        count += 1;
    }
    assert(count <= text.len);
    return count;
}

//
// Returns whether Node gives the terminal named by `TERM` colour: a name with `truecolor` or
// starting `xterm-256`, or, ignoring case, one of the terminals Node lists by name, or a name
// matching one of the patterns Node lists.
//
pub fn is_color_term(term: []const u8) bool {
    if (std.mem.indexOf(u8, term, "truecolor") != null) {
        return true;
    }
    if (std.mem.startsWith(u8, term, "xterm-256")) {
        return true;
    }
    const color_terms = [_][]const u8{
        "eterm",
        "cons25",
        "console",
        "cygwin",
        "dtterm",
        "gnome",
        "hurd",
        "jfbterm",
        "konsole",
        "kterm",
        "mlterm",
        "mosh",
        "putty",
        "st",
        "rxvt-unicode-24bit",
        "terminator",
        "xterm-kitty",
    };
    for (color_terms) |color_term| {
        if (std.ascii.eqlIgnoreCase(term, color_term)) {
            return true;
        }
    }
    return is_color_term_pattern(term);
}

//
// Returns whether a terminal name matches one of Node's colour patterns, ignoring case, as Node
// matches them against the lower-case name: it contains `ansi`, `color`, `linux` or `direct`; or
// starts with `rxvt`, `screen`, `xterm`, `vt100` or `vt220`; or matches `/^con[0-9]*x[0-9]/`.
//
pub fn is_color_term_pattern(term: []const u8) bool {
    const contained = [_][]const u8{ "ansi", "color", "linux", "direct" };
    for (contained) |part| {
        if (std.ascii.indexOfIgnoreCase(term, part) != null) {
            return true;
        }
    }
    const prefixes = [_][]const u8{ "rxvt", "screen", "xterm", "vt100", "vt220" };
    for (prefixes) |prefix| {
        if (std.ascii.startsWithIgnoreCase(term, prefix)) {
            return true;
        }
    }
    if (!std.ascii.startsWithIgnoreCase(term, "con")) {
        return false;
    }
    const rest = term["con".len..];
    const digit_count = leading_digit_count(rest);
    if (digit_count + 1 >= rest.len) {
        return false;
    }
    if (std.ascii.toLower(rest[digit_count]) != 'x') {
        return false;
    }
    return std.ascii.isDigit(rest[digit_count + 1]);
}

test {
    _ = @import("terminal.test.zig");
}
