//
// Tests for forked_process.zig: a function run in a forked child, the output and exit code the
// parent collects, and the conversion of a wait status.
//

const std = @import("std");
const builtin = @import("builtin");
const forked_process = @import("forked_process.zig");

const linux = std.os.linux;
const testing = std.testing;

//
// What a test child writes and how it ends.
//
const ChildScript = struct {
    //
    // The text the child writes to the standard output.
    //
    stdout: []const u8,

    //
    // The text the child writes to the error output.
    //
    stderr: []const u8,

    //
    // The code the child exits with, or null for the child function to return.
    //
    exit_code: ?u8,
};

//
// Writes the texts of `script` straight to the standard output and error output files, then
// exits with its code or returns.
//
fn run_child_script(script: *const ChildScript) anyerror!void {
    try write_file_all(linux.STDOUT_FILENO, script.stdout);
    try write_file_all(linux.STDERR_FILENO, script.stderr);
    if (script.exit_code) |exit_code| {
        std.process.exit(exit_code);
    }
}

//
// Writes all of `text` to `file_handle`.
//
fn write_file_all(file_handle: i32, text: []const u8) !void {
    var written: usize = 0;
    while (written < text.len) {
        const result = linux.write(file_handle, text[written..].ptr, text.len - written);
        try forked_process.check_system_call(result);
        written += result;
    }
}

//
// Returns `error.ChildScriptFailed`, for the test of a child whose function fails.
//
fn fail_child(script: *const ChildScript) anyerror!void {
    _ = script;
    return error.ChildScriptFailed;
}

//
// Ends the child with SIGKILL, for the test of a child ended by a signal.
//
fn kill_child(script: *const ChildScript) anyerror!void {
    _ = script;
    _ = linux.kill(linux.getpid(), .KILL);
    unreachable;
}

//
// Goal: the parent gets what the child wrote to each output and the code it exited with.
// Method: a child writes to both outputs and exits with 3.
//
test "run_forked collects the output and exit code" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const script: ChildScript = .{
        .stdout = "to stdout\n",
        .stderr = "to stderr\n",
        .exit_code = 3,
    };
    const forked_run = try forked_process.run_forked(gpa, &script, run_child_script);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqualStrings("to stdout\n", forked_run.stdout);
    try testing.expectEqualStrings("to stderr\n", forked_run.stderr);
    try testing.expectEqual(std.process.Child.Term{ .exited = 3 }, forked_run.term);
}

//
// Goal: a child whose function returns exits with 0, and output larger than a pipe holds is
// collected whole from both outputs.
// Method: a child writes 200000 bytes to each output and returns.
//
test "run_forked reads both outputs past the pipe size" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const large_text = try gpa.alloc(u8, 200000);
    defer gpa.free(large_text);

    @memset(large_text, 'x');
    const script: ChildScript = .{
        .stdout = large_text,
        .stderr = large_text,
        .exit_code = null,
    };
    const forked_run = try forked_process.run_forked(gpa, &script, run_child_script);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqualStrings(large_text, forked_run.stdout);
    try testing.expectEqualStrings(large_text, forked_run.stderr);
    try testing.expectEqual(std.process.Child.Term{ .exited = 0 }, forked_run.term);
}

//
// Goal: a child function that returns an error ends the child with `child_error_exit_code` and
// names the error on the error output.
// Method: a child function returns `error.ChildScriptFailed`.
//
test "run_forked reports an error the child function returns" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const script: ChildScript = .{
        .stdout = "",
        .stderr = "",
        .exit_code = null,
    };
    const forked_run = try forked_process.run_forked(gpa, &script, fail_child);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqualStrings("", forked_run.stdout);
    try testing.expectEqualStrings(
        "The forked child failed with ChildScriptFailed.\n",
        forked_run.stderr,
    );
    try testing.expectEqual(
        std.process.Child.Term{ .exited = forked_process.child_error_exit_code },
        forked_run.term,
    );
}

//
// Goal: a child ended by a signal is reported with the signal.
// Method: a child sends itself SIGKILL.
//
test "run_forked reports a child ended by a signal" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const script: ChildScript = .{
        .stdout = "",
        .stderr = "",
        .exit_code = null,
    };
    const forked_run = try forked_process.run_forked(gpa, &script, kill_child);
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expectEqual(std.process.Child.Term{ .signal = .KILL }, forked_run.term);
}

//
// Goal: each kind of wait status converts to how the child ended.
// Method: convert the statuses Linux gives for exit code 7, SIGTERM and a stopped child.
//
test "term_from_status" {
    try testing.expectEqual(
        std.process.Child.Term{ .exited = 7 },
        forked_process.term_from_status(0x0700),
    );
    try testing.expectEqual(
        std.process.Child.Term{ .signal = .TERM },
        forked_process.term_from_status(15),
    );
    try testing.expectEqual(
        std.process.Child.Term{ .unknown = 0x137f },
        forked_process.term_from_status(0x137f),
    );
}

//
// Goal: each failed system call gives the error named for its error number, any other error
// number gives `error.SystemCallFailed`, and a successful call gives no error.
// Method: check the result Linux gives for each error number, then for success.
//
test "check_system_call" {
    const cases = [_]struct {
        error_number: linux.E,
        expected: forked_process.SystemCallError,
    }{
        .{ .error_number = .BADF, .expected = error.BadFileDescriptor },
        .{ .error_number = .INTR, .expected = error.Interrupted },
        .{ .error_number = .AGAIN, .expected = error.WouldBlock },
        .{ .error_number = .NOMEM, .expected = error.OutOfMemory },
        .{ .error_number = .MFILE, .expected = error.ProcessFdQuotaExceeded },
        .{ .error_number = .NFILE, .expected = error.SystemFdQuotaExceeded },
        .{ .error_number = .CHILD, .expected = error.NoChildProcess },
        .{ .error_number = .INVAL, .expected = error.InvalidArgument },
        .{ .error_number = .PIPE, .expected = error.BrokenPipe },
        .{ .error_number = .PERM, .expected = error.SystemCallFailed },
    };
    for (cases) |case| {
        const failed_result: usize = @bitCast(-@as(isize, @intFromEnum(case.error_number)));
        try testing.expectError(case.expected, forked_process.check_system_call(failed_result));
    }
    try forked_process.check_system_call(0);
}

//
// Goal: a closed handle can no longer be used. The tests of `run_forked` above cover
// `redirect_output`, `read_pipes` and `run_forked_child`, which it calls.
// Method: close both ends of a pipe, then close one again and expect EBADF.
//
test "close_file closes the handle" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    var pipe: [2]i32 = undefined;
    try forked_process.check_system_call(linux.pipe2(&pipe, .{
        .CLOEXEC = true,
    }));
    forked_process.close_file(pipe[0]);
    forked_process.close_file(pipe[1]);
    try testing.expectEqual(linux.E.BADF, linux.errno(linux.close(pipe[0])));
}
