//
// Reads the environment variables that force colour on or off, so a program can decide what to
// set `out_has_colors` and `err_has_colors` to. It is the Zig form of the commander.js
// `useColor()`.
//

const std = @import("std");

//
// Returns false when `NO_COLOR` is set to a non-empty value or `FORCE_COLOR` is `0` or `false`,
// true when `FORCE_COLOR` is set to anything else or `CLICOLOR_FORCE` is set, and null when the
// environment does not say, in which case the program decides from whether the output is a
// terminal.
//
pub fn use_color(environ_map: *const std.process.Environ.Map) ?bool {
    if (environ_map.get("NO_COLOR")) |no_color| {
        if (no_color.len > 0) {
            return false;
        }
    }
    if (environ_map.get("FORCE_COLOR")) |force_color| {
        if (std.mem.eql(u8, force_color, "0")) {
            return false;
        }
        if (std.mem.eql(u8, force_color, "false")) {
            return false;
        }
        if (force_color.len > 0) {
            return true;
        }
    }
    if (environ_map.get("CLICOLOR_FORCE") != null) {
        return true;
    }
    return null;
}

test {
    _ = @import("use_color.test.zig");
}
