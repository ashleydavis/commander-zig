//
// Tests for arguments_custom_processing.zig: each command line in its header comment, run through
// the example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const commander = @import("commander");
const forked_main = @import("forked_main");
const arguments_custom_processing = @import("arguments_custom_processing.zig");

test "arguments_custom_processing add --help" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "add", "--help" },
        .stdout =
        \\Usage: arguments_custom_processing add [options] <first> [second]
        \\
        \\Arguments:
        \\  first       integer argument
        \\  second      integer argument (default: 1000)
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        ,
    });
}

test "arguments_custom_processing add 2" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "add", "2" },
        .stdout =
        \\2 + 1000 = 1002
        \\
        ,
    });
}

test "arguments_custom_processing add 12 56" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "add", "12", "56" },
        .stdout =
        \\12 + 56 = 68
        \\
        ,
    });
}

test "arguments_custom_processing sum 1 2 3" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "sum", "1", "2", "3" },
        .stdout =
        \\sum is 6
        \\
        ,
    });
}

test "arguments_custom_processing add 1.5 2x" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "add", "1.5", "2x" },
        .stdout =
        \\1 + 2 = 3
        \\
        ,
    });
}

test "arguments_custom_processing sum silly" {
    try forked_main.expect_main_run(arguments_custom_processing.main, &.{
        .args = &.{ "arguments_custom_processing", "sum", "silly" },
        .exit_code = 1,
        .stderr =
        \\error: command-argument value 'silly' is invalid for argument 'value'. Not a number.
        \\
        ,
    });
}

//
// Goal: `number_of` stops on a value that is not a number, which the argument parsers of this
// program never return.
// Method: call it with a boolean in a forked child.
//
test "number_of stops on a value that is not a number" {
    try forked_main.expect_child_panic(
        commander.Value{ .boolean = true },
        number_of_boolean,
        "reached unreachable code",
    );
}

//
// Calls `number_of` with `value`, for the test above.
//
fn number_of_boolean(value: commander.Value) anyerror!void {
    _ = arguments_custom_processing.number_of(value);
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "arguments_custom_processing frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        arguments_custom_processing.main,
        &.{"arguments_custom_processing"},
        0,
    );
}
