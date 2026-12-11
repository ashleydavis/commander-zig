//
// Tests for forked_main.zig: the `std.process.Init` a `main` gets, and the checks on what the
// forked child writes and exits with.
//

const std = @import("std");
const builtin = @import("builtin");
const forked_main = @import("forked_main.zig");
const forked_process = @import("forked_process.zig");

const testing = std.testing;

//
// A `main` that writes its arguments and the value of `GREETING` to the standard output, then
// exits with the code given as its last argument, or returns when that argument is `return`.
//
fn echo_main(init: std.process.Init) !void {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    var stdout_buffer: [256]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    const stdout = &stdout_writer.interface;
    for (argv) |arg| {
        try stdout.print("{s}\n", .{arg});
    }
    try stdout.print("GREETING={s}\n", .{init.environ_map.get("GREETING").?});
    try stdout.flush();
    const last_arg = argv[argv.len - 1];
    if (!std.mem.eql(u8, last_arg, "return")) {
        std.process.exit(try std.fmt.parseInt(u8, last_arg, 10));
    }
}

//
// A `main` that allocates and does not free, for the leak check.
//
fn leaking_main(init: std.process.Init) !void {
    _ = try init.gpa.alloc(u8, 16);
}

//
// Goal: `main` gets the arguments and environment variables, and the output and exit code are
// checked.
// Method: run echo_main once returning and once exiting with 4.
//
test "expect_main_run passes the arguments and environment" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "GREETING",
            .value = "hello",
        },
    };
    try forked_main.expect_main_run(echo_main, &.{
        .args = &.{ "echo", "return" },
        .environment = &environment,
        .stdout = "echo\nreturn\nGREETING=hello\n",
    });
    try forked_main.expect_main_run(echo_main, &.{
        .args = &.{ "echo", "4" },
        .environment = &environment,
        .exit_code = 4,
        .stdout = "echo\n4\nGREETING=hello\n",
    });
}

//
// Goal: a `main` that returns without freeing what it allocated fails the child.
// Method: run leaking_main through `MainChild` and expect the child error exit code and the
// leak named on the error output, after the allocator's own leak report.
//
test "MainChild fails a main that leaks" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    const gpa = testing.allocator;
    const main_run: forked_main.MainRun = .{
        .args = &.{"leaking"},
    };
    const forked_run = try forked_process.run_forked(
        gpa,
        &main_run,
        forked_main.MainChild(leaking_main).run,
    );
    defer forked_process.free_forked_run(gpa, &forked_run);

    try testing.expect(std.mem.endsWith(
        u8,
        forked_run.stderr,
        "The forked child failed with MemoryLeaked.\n",
    ));
    try testing.expectEqual(
        std.process.Child.Term{ .exited = forked_process.child_error_exit_code },
        forked_run.term,
    );
}

//
// Goal: `run_main` builds an `Init` a `main` can use without a fork, and frees what it built.
// Method: run counting_main in this process with the testing allocator, which fails the test
// on a leak.
//
test "run_main calls main with the built Init" {
    try forked_main.run_main(testing.allocator, counting_main, &.{
        .args = &.{ "counting", "one", "two" },
    });
}

//
// A `main` that checks it got three arguments and an empty environment, writing nothing, so it
// can run in the test process.
//
fn counting_main(init: std.process.Init) !void {
    const argv = try init.minimal.args.toSlice(init.arena.allocator());
    try testing.expectEqual(@as(usize, 3), argv.len);
    try testing.expectEqual(@as(u32, 0), init.environ_map.count());
}

//
// Reaches unreachable code, for the test of `expect_child_panic`.
//
fn reach_unreachable(value: u32) anyerror!void {
    if (value > 0) {
        unreachable;
    }
}

//
// Goal: a child that panics passes `expect_child_panic` when the message matches.
// Method: reach unreachable code in the child.
//
test "expect_child_panic checks the panic message" {
    if (builtin.os.tag != .linux) {
        return error.SkipZigTest;
    }
    try forked_main.expect_child_panic(@as(u32, 1), reach_unreachable, "reached unreachable code");
}
