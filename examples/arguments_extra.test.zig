//
// Tests for arguments_extra.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const arguments_extra = @import("arguments_extra.zig");

const testing = std.testing;

test "arguments_extra --help" {
    try forked_main.expect_main_run(arguments_extra.main, &.{
        .args = &.{ "arguments_extra", "--help" },
        .stdout =
        \\Usage: arguments_extra [options] <drink-size> [timeout]
        \\
        \\Arguments:
        \\  drink-size  drink cup size (choices: "small", "medium", "large")
        \\  timeout     timeout in seconds (default: one minute)
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        ,
    });
}

test "arguments_extra huge" {
    try forked_main.expect_main_run(arguments_extra.main, &.{
        .args = &.{ "arguments_extra", "huge" },
        .exit_code = 1,
        .stderr =
        "error: command-argument value 'huge' is invalid for argument 'drink-size'. Allowed choi"
        ++ "ces are small, medium, large.\n",
    });
}

test "arguments_extra small" {
    try forked_main.expect_main_run(arguments_extra.main, &.{
        .args = &.{ "arguments_extra", "small" },
        .stdout =
        \\Drink size: small
        \\Timeout (s): 60
        \\
        ,
    });
}

test "arguments_extra medium 30" {
    try forked_main.expect_main_run(arguments_extra.main, &.{
        .args = &.{ "arguments_extra", "medium", "30" },
        .stdout =
        \\Drink size: medium
        \\Timeout (s): 30
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "arguments_extra frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(arguments_extra.main, &.{"arguments_extra"}, 0);
}

//
// Runs `drink_action` on a command whose timeout is a boolean, for the test below.
//
fn drink_with_boolean_timeout(unused: void) anyerror!void {
    _ = unused;
    const gpa = testing.allocator;
    var output: std.Io.Writer.Allocating = .init(gpa);
    defer output.deinit();

    var command: commander.Command = .{};
    defer command.deinit(gpa);

    command.output = .{
        .out = &output.writer,
        .err = &output.writer,
    };
    try command.processed_args.append(gpa, try commander.clone_value(gpa, .{
        .string = "small",
    }));
    try command.processed_args.append(gpa, .{
        .boolean = true,
    });
    try arguments_extra.drink_action(gpa, testing.io, &command);
}

//
// Goal: `drink_action` stops on a timeout that is not a number or text, which the `timeout`
// argument never holds.
// Method: run it in a forked child with a boolean timeout.
//
test "drink_action stops on a boolean timeout" {
    try forked_main.expect_child_panic({}, drink_with_boolean_timeout, "reached unreachable code");
}
