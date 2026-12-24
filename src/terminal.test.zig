//
// Tests for terminal.zig. They open a pseudo-terminal of their own, so they never depend on where
// the test run writes.
//

const std = @import("std");
const builtin = @import("builtin");
const terminal_module = @import("terminal.zig");

const testing = std.testing;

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

