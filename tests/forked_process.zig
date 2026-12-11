//
// Runs a function in a forked child process and collects the code the child exits with and
// everything it writes to the standard output and the error output. A unit test uses it to run
// code that ends the process, such as a parse that stops, and to check how the process ended.
// kcov follows forked children, so the lines a child runs count toward the coverage of the test
// binary. It uses Linux system calls, so the tests that use it run on Linux only.
//

const std = @import("std");
const builtin = @import("builtin");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;
const linux = std.os.linux;

//
// The exit code of a child whose function returned an error. The child writes the error to its
// error output first, so a test that compares the output shows it. 101 is outside the codes
// commander uses (0 and 1) and the codes the examples choose.
//
pub const child_error_exit_code: u8 = 101;

//
// The most reads `run_forked` makes from the pipes of one child. Each read returns at least one
// byte or the end of a pipe, so this bounds the output of a child at this many bytes.
//
const pipe_read_count_max: u32 = 1 << 20;

//
// How a child process ended and what it wrote. Free it with `free_forked_run`.
//
pub const ForkedRun = struct {
    //
    // How the child ended: the code it exited with, or the signal that ended it.
    //
    term: std.process.Child.Term,

    //
    // Everything the child wrote to the standard output, owned by the caller.
    //
    stdout: []u8,

    //
    // Everything the child wrote to the error output, owned by the caller.
    //
    stderr: []u8,
};

//
// Frees the output `run_forked` collected, with the allocator `run_forked` was given.
//
pub fn free_forked_run(gpa: Allocator, forked_run: *const ForkedRun) void {
    gpa.free(forked_run.stdout);
    gpa.free(forked_run.stderr);
}

//
// The pipes a child writes its standard output and error output to. Index 0 of each is the end
// the parent reads, index 1 the end the child writes.
//
pub const OutputPipes = struct {
    //
    // The pipe for the standard output.
    //
    stdout: [2]i32,

    //
    // The pipe for the error output.
    //
    stderr: [2]i32,
};

//
// Forks, calls `child_fn` with `context` in the child with its standard output and error output
// sent to pipes, and returns how the child ended and what it wrote, owned by the caller. The
// child exits with 0 when `child_fn` returns, and with `child_error_exit_code` when it returns
// an error. On a system other than Linux it returns `error.SkipZigTest`, so the calling test is
// skipped.
//
pub fn run_forked(
    gpa: Allocator,
    context: anytype,
    comptime child_fn: fn (@TypeOf(context)) anyerror!void,
) !ForkedRun {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    var pipes: OutputPipes = undefined;
    try check_system_call(linux.pipe2(&pipes.stdout, .{
        .CLOEXEC = true,
    }));
    defer close_file(pipes.stdout[0]);

    check_system_call(linux.pipe2(&pipes.stderr, .{
        .CLOEXEC = true,
    })) catch |err| {
        close_file(pipes.stdout[1]);
        return err;
    };
    defer close_file(pipes.stderr[0]);

    const fork_result = linux.fork();
    if (fork_result == 0) {
        run_forked_child(&pipes, context, child_fn);
    }

    //
    // The parent closes its copies of the write ends, failed fork or not, so each pipe ends
    // when the child's copies close.
    //
    close_file(pipes.stdout[1]);
    close_file(pipes.stderr[1]);
    try check_system_call(fork_result);

    var stdout: std.ArrayList(u8) = .empty;
    defer stdout.deinit(gpa);

    var stderr: std.ArrayList(u8) = .empty;
    defer stderr.deinit(gpa);

    try read_pipes(gpa, &pipes, &stdout, &stderr);

    var status: u32 = 0;
    try check_system_call(linux.waitpid(@intCast(fork_result), &status, 0));
    const stdout_owned = try stdout.toOwnedSlice(gpa);
    errdefer gpa.free(stdout_owned);

    const stderr_owned = try stderr.toOwnedSlice(gpa);
    return .{
        .term = term_from_status(status),
        .stdout = stdout_owned,
        .stderr = stderr_owned,
    };
}

//
// Runs in the forked child: sends the standard output and error output to the write ends of
// `pipes`, closes every pipe file it was given, calls `child_fn` with `context` and ends the
// process. It never returns to the test runner, which runs on in the parent.
//
pub fn run_forked_child(
    pipes: *const OutputPipes,
    context: anytype,
    comptime child_fn: fn (@TypeOf(context)) anyerror!void,
) noreturn {
    redirect_output(pipes) catch |err| {
        std.debug.print("The forked child could not redirect its output: {s}\n", .{
            @errorName(err),
        });
        std.process.exit(child_error_exit_code);
    };
    child_fn(context) catch |err| {
        std.debug.print("The forked child failed with {s}.\n", .{@errorName(err)});
        std.process.exit(child_error_exit_code);
    };
    std.process.exit(0);
}

//
// Makes the write ends of `pipes` the standard output and error output of this process, then
// closes the pipe files, so only the standard output and error output keep the pipes open and
// the parent sees the end of each pipe when the child and its own children have ended.
//
pub fn redirect_output(pipes: *const OutputPipes) !void {
    try check_system_call(linux.dup2(pipes.stdout[1], linux.STDOUT_FILENO));
    try check_system_call(linux.dup2(pipes.stderr[1], linux.STDERR_FILENO));
    for ([_]i32{
        pipes.stdout[0],
        pipes.stdout[1],
        pipes.stderr[0],
        pipes.stderr[1],
    }) |pipe_file| {
        assert(pipe_file > linux.STDERR_FILENO);
        close_file(pipe_file);
    }
}

//
// Reads the read ends of `pipes` into `stdout` and `stderr` until both pipes end. It waits on
// both at once, so a child that fills one pipe while the parent waits on the other cannot block.
//
pub fn read_pipes(
    gpa: Allocator,
    pipes: *const OutputPipes,
    stdout: *std.ArrayList(u8),
    stderr: *std.ArrayList(u8),
) !void {
    var poll_files = [_]std.posix.pollfd{
        .{
            .fd = pipes.stdout[0],
            .events = std.posix.POLL.IN,
            .revents = 0,
        },
        .{
            .fd = pipes.stderr[0],
            .events = std.posix.POLL.IN,
            .revents = 0,
        },
    };
    const outputs = [_]*std.ArrayList(u8){
        stdout,
        stderr,
    };
    var open_count: u32 = poll_files.len;
    var read_count: u32 = 0;
    while (open_count > 0) {
        assert(read_count < pipe_read_count_max);
        _ = try std.posix.poll(&poll_files, -1);
        for (&poll_files, outputs) |*poll_file, output| {
            if (poll_file.revents != 0) {
                var buffer: [4096]u8 = undefined;
                const byte_count = try std.posix.read(poll_file.fd, &buffer);
                read_count += 1;
                if (byte_count == 0) {
                    //
                    // A negative file is one poll leaves out, so the ended pipe is not polled
                    // again.
                    //
                    poll_file.fd = -1;
                    open_count -= 1;
                } else {
                    try output.appendSlice(gpa, buffer[0..byte_count]);
                }
            }
        }
    }
    assert(poll_files[0].fd == -1);
    assert(poll_files[1].fd == -1);
}

//
// Converts `status`, as `waitpid` returns it for a child that has ended, into how the child
// ended, so a test can compare it with `.{ .exited = code }`.
//
pub fn term_from_status(status: u32) std.process.Child.Term {
    if (linux.W.IFEXITED(status)) {
        return .{
            .exited = linux.W.EXITSTATUS(status),
        };
    }
    if (linux.W.IFSIGNALED(status)) {
        return .{
            .signal = linux.W.TERMSIG(status),
        };
    }
    return .{
        .unknown = status,
    };
}

//
// The errors a failed `pipe2`, `fork`, `dup2`, `waitpid` or `write` returns, one for each error
// number those calls give, so the error name says why the call failed.
//
pub const SystemCallError = error{
    BadFileDescriptor,
    Interrupted,
    WouldBlock,
    OutOfMemory,
    ProcessFdQuotaExceeded,
    SystemFdQuotaExceeded,
    NoChildProcess,
    InvalidArgument,
    BrokenPipe,
    SystemCallFailed,
};

//
// Returns the error for `result`, the return value of a Linux system call, when it is an error,
// so a failed `pipe2`, `fork`, `dup2`, `waitpid` or `write` stops the test with the reason.
//
pub fn check_system_call(result: usize) SystemCallError!void {
    return switch (linux.errno(result)) {
        .SUCCESS => {},
        .BADF => error.BadFileDescriptor,
        .INTR => error.Interrupted,
        .AGAIN => error.WouldBlock,
        .NOMEM => error.OutOfMemory,
        .MFILE => error.ProcessFdQuotaExceeded,
        .NFILE => error.SystemFdQuotaExceeded,
        .CHILD => error.NoChildProcess,
        .INVAL => error.InvalidArgument,
        .PIPE => error.BrokenPipe,
        else => error.SystemCallFailed,
    };
}

//
// Closes the file `file_handle`. A close that fails means the handle was wrong, which is a bug in
// this file, so it is an assertion.
//
pub fn close_file(file_handle: i32) void {
    assert(file_handle >= 0);
    const result = linux.close(file_handle);
    assert(linux.errno(result) == .SUCCESS);
}

test {
    _ = @import("forked_process.test.zig");
}
