//
// Reads the column count of the terminal an output goes to. Commander's default output settings
// use it, as commander.js reads `process.stdout.columns`.
//

const std = @import("std");
const builtin = @import("builtin");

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

test {
    _ = @import("terminal.test.zig");
}
