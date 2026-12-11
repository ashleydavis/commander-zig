//
// Tests for display_error.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const display_error = @import("display_error.zig");

test "display_error abc" {
    try forked_main.expect_main_run(display_error.main, &.{
        .args = &.{ "display_error", "abc" },
        .exit_code = 1,
        .stderr =
        \\Password must be longer than four characters
        \\
        ,
    });
}

test "display_error secret --simulate-failure" {
    try forked_main.expect_main_run(display_error.main, &.{
        .args = &.{ "display_error", "secret", "--simulate-failure" },
        .exit_code = 2,
        .stderr =
        \\Custom processing has failed
        \\
        ,
    });
}

test "display_error secret" {
    try forked_main.expect_main_run(display_error.main, &.{
        .args = &.{ "display_error", "secret" },
        .stdout =
        \\Password accepted
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "display_error frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(display_error.main, &.{"display_error"}, 0);
}
